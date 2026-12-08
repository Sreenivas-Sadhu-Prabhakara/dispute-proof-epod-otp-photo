import 'dart:convert';

import 'package:epod/domain/archive.dart';
import 'package:epod/domain/delivery.dart';
import 'package:epod/domain/shipment.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

/// Two bookings; the first attempted once (failed) and then delivered.
Archive sample() {
  final (s1, _) = booked(ref: 'AWB-1', id: 's1');
  final (s2, _) = booked(ref: 'AWB-2', id: 's2');
  var a = Archive.empty.withShipment(s1).withShipment(s2);
  DeliveryRecord seal(DeliveryDraft d, String id, DateTime at) => d.seal(
    id: 'r${a.nextSeq}',
    seq: a.nextSeq,
    shipment: a.shipmentById(id)!,
    prevHash: a.lastHash,
    now: at,
    utcOffsetMinutes: 330,
  );
  final failed = DeliveryDraft(outcome: Outcome.failed)
    ..fix = fix()
    ..failReason = FailReason.notAvailable;
  var r = seal(failed, 's1', t0);
  a = a.withRecord(r, updated: a.shipmentById('s1')!);
  r = seal(fullDraft(), 's1', t0.add(const Duration(days: 1)));
  a = a.withRecord(r, updated: a.shipmentById('s1')!);
  return a;
}

/// Edits one field of one stored record, as someone with the file might.
Archive tamper(Archive a, int index, String key, Object? value) {
  final json = jsonDecode(jsonEncode(a.toJson())) as Map<String, Object?>;
  ((json['records'] as List)[index] as Map)[key] = value;
  return Archive.fromJson(json);
}

void main() {
  test('records chain and move the status on', () {
    final a = sample();
    expect(a.records.map((r) => r.seq), [1, 2]);
    expect(a.records[1].prevHash, a.records[0].hash);
    expect(a.records[0].prevHash, genesisHash);
    expect(a.shipmentById('s1')!.status, ShipmentStatus.delivered);
    expect(a.shipmentById('s2')!.status, ShipmentStatus.pending);
    expect(a.recordsFor('s1'), hasLength(2));
    expect(a.deliveryOf('s1')!.seq, 2);
    expect(a.verify(), isEmpty);
  });

  test('a failed attempt sets the status to attempted', () {
    final (s, _) = booked();
    var a = Archive.empty.withShipment(s);
    final r =
        (DeliveryDraft(outcome: Outcome.failed)
              ..noFixReason = 'GPS off in the lift lobby'
              ..failReason = FailReason.closed)
            .seal(
              id: 'r1',
              seq: 1,
              shipment: s,
              prevHash: genesisHash,
              now: t0,
              utcOffsetMinutes: 330,
            );
    a = a.withRecord(r, updated: s);
    expect(a.shipmentById(s.id)!.status, ShipmentStatus.attempted);
  });

  test('refuses a record that does not continue the chain', () {
    final a = sample();
    final r = fullDraft().seal(
      id: 'x',
      seq: 3,
      shipment: a.shipmentById('s2')!,
      prevHash: genesisHash,
      now: t0,
      utcOffsetMinutes: 0,
    );
    expect(
      () => a.withRecord(r, updated: a.shipmentById('s2')!),
      throwsStateError,
    );
  });

  test('refuses a second delivery of the same consignment', () {
    final a = sample();
    final r = fullDraft().seal(
      id: 'x',
      seq: a.nextSeq,
      shipment: a.shipmentById('s1')!,
      prevHash: a.lastHash,
      now: t0,
      utcOffsetMinutes: 0,
    );
    expect(
      () => a.withRecord(r, updated: a.shipmentById('s1')!),
      throwsStateError,
    );
  });

  test('refuses changing booked details once an attempt is sealed', () {
    final a = sample();
    final s1 = a.shipmentById('s1')!;
    final edited = (draft(
      ref: 'AWB-1',
    )..address = 'Somewhere else').build(id: 's1', now: t0, otp: s1.otp);
    expect(() => a.withShipment(edited), throwsStateError);
    // The untouched booking is still editable.
    final s2 = a.shipmentById('s2')!;
    final edited2 = (draft(
      ref: 'AWB-2',
    )..address = 'New address').build(id: 's2', now: t0, otp: s2.otp);
    expect(a.withShipment(edited2).shipmentById('s2')!.address, 'New address');
  });

  group('verify finds tampering', () {
    test('a changed delivery time', () {
      final bad = tamper(sample(), 1, 'at', '2026-12-01T00:00:00.000Z');
      final p = bad.verify();
      expect(p.single.seq, 2);
      expect(p.single.message, contains('hash mismatch'));
    });

    test('a changed recipient name', () {
      final p = tamper(sample(), 1, 'receivedBy', 'Someone else').verify();
      expect(p.single.message, contains('hash mismatch'));
    });

    test('a forged hash breaks the link to the next record', () {
      final a = sample();
      final json = jsonDecode(jsonEncode(a.toJson())) as Map<String, Object?>;
      final rec0 = (json['records'] as List)[0] as Map;
      rec0['remarks'] = 'edited';
      final forged = DeliveryRecord.fromJson(rec0.cast<String, Object?>());
      rec0['hash'] = forged.recomputeHash(); // re-sealed by the tamperer
      final p = Archive.fromJson(json).verify();
      expect(p.single.seq, 2);
      expect(p.single.message, contains('link'));
    });

    test('a deleted record breaks the sequence and the link', () {
      final a = sample();
      final cut = Archive(shipments: a.shipments, records: [a.records[1]]);
      final p = cut.verify().map((e) => e.message).join('\n');
      expect(p, contains('Sequence number 2'));
      expect(p, contains('link'));
    });

    test('booked details changed in the file', () {
      final a = sample();
      final json = jsonDecode(jsonEncode(a.toJson())) as Map<String, Object?>;
      ((json['shipments'] as List)[0] as Map)['consigneeName'] = 'Other';
      final p = Archive.fromJson(json).verify();
      expect(p, hasLength(2)); // both attempts on that consignment
      expect(p.first.message, contains('booked details'));
    });

    test('a missing or swapped photo', () {
      final a = sample();
      final name = a.records[1].photos.single.fileName;
      expect(a.verify(photoHashes: {name: 'a' * 64}), isEmpty);
      expect(
        a.verify(photoHashes: {name: null}).single.message,
        contains('missing'),
      );
      expect(
        a.verify(photoHashes: {name: 'c' * 64}).single.message,
        contains('altered'),
      );
    });
  });

  group('search', () {
    test('finds by any word, across fields, newest first', () {
      final a = sample();
      expect(a.search(const ArchiveQuery()).map((s) => s.id), ['s2', 's1']);
      expect(a.search(const ArchiveQuery(text: 'awb-2')).single.id, 's2');
      expect(
        a.search(const ArchiveQuery(text: 'ramesh mg road')),
        hasLength(2),
      );
      expect(a.search(const ArchiveQuery(text: 'dc/2026')), hasLength(2));
      expect(a.search(const ArchiveQuery(text: 'nobody')), isEmpty);
    });

    test('filters by status and by delivery date', () {
      final a = sample();
      expect(
        a
            .search(const ArchiveQuery(status: ShipmentStatus.delivered))
            .single
            .id,
        's1',
      );
      final day2 = t0.add(const Duration(days: 1));
      expect(a.search(ArchiveQuery(from: day2)).single.id, 's1');
      expect(a.search(ArchiveQuery(to: day2)).single.id, 's2');
    });
  });

  test('JSON round trip keeps the chain verifiable', () {
    final a = sample();
    final back = Archive.fromJson(jsonDecode(jsonEncode(a.toJson())));
    expect(back.records, hasLength(2));
    expect(back.verify(), isEmpty);
  });

  test('a file that is not an archive is a FormatException', () {
    expect(() => Archive.fromJson({'x': 1}), throwsFormatException);
    expect(
      () => Archive.fromJson({'format': 'epod-archive-v1', 'shipments': 3}),
      throwsFormatException,
    );
  });
}

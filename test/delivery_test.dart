import 'package:epod/domain/delivery.dart';
import 'package:epod/domain/geo.dart';
import 'package:epod/domain/signature.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  group('what blocks sealing a delivery', () {
    test('a complete draft has nothing missing and no weaknesses', () {
      final d = fullDraft();
      expect(d.missing(), isEmpty);
      expect(d.weaknesses(t0), isEmpty);
    });

    test('an empty draft lists every missing piece', () {
      final m = DeliveryDraft().missing();
      expect(m, hasLength(5));
      expect(
        m.join(' '),
        allOf(
          contains('GPS'),
          contains('OTP'),
          contains('photo'),
          contains('name'),
          contains('signature'),
        ),
      );
    });

    test('no OTP is allowed only with a reason, and is then a weakness', () {
      final d = fullDraft()..otpVerified = false;
      expect(d.missing().single, contains('OTP'));
      d.otpWaiver = 'abc';
      expect(d.missing(), isNotEmpty, reason: 'too short to be a reason');
      d.otpWaiver = 'Recipient phone dead';
      expect(d.missing(), isEmpty);
      expect(d.weaknesses(t0).single, contains('Recipient phone dead'));
    });

    test('no GPS is allowed only with a reason', () {
      final d = fullDraft()..fix = null;
      expect(d.missing().single, contains('GPS'));
      d.noFixReason = 'Basement loading bay';
      expect(d.missing(), isEmpty);
      expect(d.weaknesses(t0).single, contains('No GPS'));
    });

    test('an impossible fix counts as no fix', () {
      final d = fullDraft()
        ..fix = GeoFix(latE6: 0, lonE6: 0, accuracyM: 5, at: t0);
      expect(d.missing().single, contains('GPS'));
    });

    test('damage or shortage must be described', () {
      final d = fullDraft()..condition = Condition.damaged;
      expect(d.missing().single, contains('damage'));
      d.remarks = 'Carton 2 crushed at one corner';
      expect(d.missing(), isEmpty);
    });

    test('a tap is not a signature', () {
      final d = fullDraft()
        ..signature = const Signature(
          strokes: [],
          width: 300,
          height: 200,
        ).addPoint(const SigPoint(3, 3), newStroke: true);
      expect(d.missing().single, contains('signature'));
    });

    test('a failed attempt needs a reason and a location, not an OTP', () {
      final d = DeliveryDraft(outcome: Outcome.failed)..fix = fix();
      expect(d.missing().single, contains('could not be delivered'));
      d.failReason = FailReason.notAvailable;
      expect(d.missing(), isEmpty);
      d.failReason = FailReason.other;
      expect(d.missing().single, contains('remarks'));
    });
  });

  group('weaknesses printed on the POD', () {
    test('coarse, mocked and stale GPS are each flagged', () {
      final d = fullDraft()
        ..fix = fix(
          acc: 450,
          mocked: true,
          at: t0.subtract(const Duration(minutes: 25)),
        );
      final w = d.weaknesses(t0).join('\n');
      expect(w, contains('±450 m'));
      expect(w, contains('mock'));
      expect(w, contains('25 minutes'));
    });

    test('handing to someone other than the consignee is flagged', () {
      final d = fullDraft()..relation = Relation.security;
      expect(d.weaknesses(t0).single, contains('security'));
    });
  });

  group('sealing', () {
    test('refuses an incomplete draft', () {
      final (s, _) = booked();
      expect(
        () => DeliveryDraft().seal(
          id: 'r1',
          seq: 1,
          shipment: s,
          prevHash: genesisHash,
          now: t0,
          utcOffsetMinutes: 330,
        ),
        throwsStateError,
      );
    });

    test('the hash covers the evidence and recomputes identically', () {
      final (s, _) = booked();
      final r = fullDraft().seal(
        id: 'r1',
        seq: 1,
        shipment: s,
        prevHash: genesisHash,
        now: t0,
        utcOffsetMinutes: 330,
      );
      expect(r.hash, hasLength(64));
      expect(r.recomputeHash(), r.hash);
      expect(r.shipmentHash, sha256OfText(s.canonical()));
      expect(r.localTime, '2026-12-08 14:30 (UTC+05:30)');

      final back = DeliveryRecord.fromJson(r.toJson());
      expect(back.recomputeHash(), r.hash);
    });

    test('changing any single piece of evidence changes the hash', () {
      final (s, _) = booked();
      DeliveryRecord seal(DeliveryDraft d, {String prev = genesisHash}) =>
          d.seal(
            id: 'r1',
            seq: 1,
            shipment: s,
            prevHash: prev,
            now: t0,
            utcOffsetMinutes: 330,
          );
      final base = seal(fullDraft()).hash;
      final variants = [
        seal(fullDraft()..receivedBy = 'Someone'),
        seal(fullDraft()..photos[0] = photo('b' * 64)),
        seal(
          fullDraft()
            ..signature = scribble().addPoint(
              const SigPoint(1, 1),
              newStroke: true,
            ),
        ),
        seal(fullDraft()..fix = fix(acc: 9)),
        seal(fullDraft()..remarks = 'left at door'),
        seal(fullDraft(), prev: 'f' * 64),
      ];
      for (final v in variants) {
        expect(v.hash, isNot(base));
      }
    });

    test('a failed attempt keeps no recipient or signature', () {
      final (s, _) = booked();
      final d = DeliveryDraft(outcome: Outcome.failed)
        ..fix = fix()
        ..failReason = FailReason.refused
        ..receivedBy = 'stale text from the form'
        ..signature = scribble();
      final r = d.seal(
        id: 'r1',
        seq: 1,
        shipment: s,
        prevHash: genesisHash,
        now: t0,
        utcOffsetMinutes: 480,
      );
      expect(r.receivedBy, isEmpty);
      expect(r.signature, isNull);
      expect(r.otpVerified, isFalse);
      expect(r.localTime, '2026-12-08 17:00 (UTC+08:00)');
    });
  });

  test('negative UTC offsets format correctly', () {
    expect(formatLocal(t0, -90), '2026-12-08 07:30 (UTC-01:30)');
  });
}

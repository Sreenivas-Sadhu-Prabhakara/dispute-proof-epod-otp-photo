/// The searchable archive: every booked consignment and the hash-chained
/// record of every attempt to deliver it.
library;

import 'delivery.dart';
import 'shipment.dart';

class Archive {
  const Archive({required this.shipments, required this.records});

  static const Archive empty = Archive(shipments: [], records: []);

  /// Newest booking last.
  final List<Shipment> shipments;

  /// In chain order, `seq` 1, 2, 3 …
  final List<DeliveryRecord> records;

  Shipment? shipmentById(String id) {
    for (final s in shipments) {
      if (s.id == id) return s;
    }
    return null;
  }

  /// Every attempt for one consignment, oldest first.
  List<DeliveryRecord> recordsFor(String shipmentId) =>
      records.where((r) => r.shipmentId == shipmentId).toList();

  /// The record that closed a consignment, if it has been delivered.
  DeliveryRecord? deliveryOf(String shipmentId) {
    for (final r in records) {
      if (r.shipmentId == shipmentId && r.outcome == Outcome.delivered) {
        return r;
      }
    }
    return null;
  }

  String get lastHash => records.isEmpty ? genesisHash : records.last.hash;
  int get nextSeq => records.length + 1;

  Iterable<String> get references => shipments.map((s) => s.reference);

  /// Adds a new booking, or replaces a booking's OTP lock. A booking's facts
  /// cannot be changed once a delivery attempt has been recorded against it —
  /// the attempt's hash covers them.
  Archive withShipment(Shipment s) {
    final i = shipments.indexWhere((x) => x.id == s.id);
    if (i < 0) return Archive(shipments: [...shipments, s], records: records);
    if (records.any((r) => r.shipmentId == s.id) &&
        s.canonical() != shipments[i].canonical()) {
      throw StateError('Booked details are sealed by a delivery attempt.');
    }
    return Archive(shipments: [...shipments]..[i] = s, records: records);
  }

  /// Appends a sealed record and moves the consignment's status on. Refuses a
  /// record that does not continue the chain, and a second delivery.
  Archive withRecord(DeliveryRecord r, {required Shipment updated}) {
    if (r.seq != nextSeq || r.prevHash != lastHash) {
      throw StateError('Record does not continue the chain.');
    }
    if (r.recomputeHash() != r.hash) {
      throw StateError('Record hash does not match its contents.');
    }
    final current = shipmentById(r.shipmentId);
    if (current == null || updated.id != current.id) {
      throw StateError('Unknown consignment.');
    }
    if (current.status == ShipmentStatus.delivered) {
      throw StateError('Already delivered.');
    }
    final status = r.outcome == Outcome.delivered
        ? ShipmentStatus.delivered
        : ShipmentStatus.attempted;
    return Archive(
      shipments: [
        for (final s in shipments)
          s.id == updated.id ? updated.copyWith(status: status) : s,
      ],
      records: [...records, r],
    );
  }

  /// Bookings matching [q], newest first.
  List<Shipment> search(ArchiveQuery q) {
    final terms = q.text
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList();
    final out = shipments.where((s) {
      if (q.status != null && s.status != q.status) return false;
      final when = deliveryOf(s.id)?.at ?? s.createdAt;
      if (q.from != null && when.isBefore(q.from!)) return false;
      if (q.to != null && !when.isBefore(q.to!)) return false;
      if (terms.isEmpty) return true;
      final hay = [
        s.reference,
        s.shipperName,
        s.consigneeName,
        s.consigneePhone,
        s.address,
        s.contents,
        s.docNumber,
        deliveryOf(s.id)?.receivedBy ?? '',
      ].join(' ').toLowerCase();
      return terms.every(hay.contains);
    }).toList();
    return out.reversed.toList();
  }

  /// Walks the whole chain and reports every record that no longer matches
  /// what was sealed.
  ///
  /// [photoHashes] maps a photo file name to the SHA-256 of the file as it is
  /// on disk now, or to `null` if the file is gone. Photos not in the map are
  /// not checked (the caller could not read them).
  List<ChainProblem> verify({Map<String, String?> photoHashes = const {}}) {
    final problems = <ChainProblem>[];
    var prev = genesisHash;
    final deliveredIds = <String>{};
    for (var i = 0; i < records.length; i++) {
      final r = records[i];
      void add(String what) =>
          problems.add(ChainProblem(r.seq, r.shipmentId, what));
      if (r.seq != i + 1) {
        add('Sequence number ${r.seq} where ${i + 1} was expected.');
      }
      if (r.prevHash != prev) add('Does not link to the record before it.');
      if (r.recomputeHash() != r.hash) {
        add('Contents changed after sealing (hash mismatch).');
      }
      final s = shipmentById(r.shipmentId);
      if (s == null) {
        add('Its consignment is missing from the archive.');
      } else if (sha256OfText(s.canonical()) != r.shipmentHash) {
        add(
          'The consignment\'s booked details were changed after this record.',
        );
      }
      if (r.outcome == Outcome.delivered && !deliveredIds.add(r.shipmentId)) {
        add('A second "delivered" record for the same consignment.');
      }
      for (final p in r.photos) {
        if (!photoHashes.containsKey(p.fileName)) continue;
        final actual = photoHashes[p.fileName];
        if (actual == null) {
          add('Photo ${p.fileName} is missing.');
        } else if (actual != p.sha256) {
          add('Photo ${p.fileName} was altered.');
        }
      }
      prev = r.hash;
    }
    return problems;
  }

  Map<String, Object?> toJson() => {
    'format': 'epod-archive-v1',
    'shipments': [for (final s in shipments) s.toJson()],
    'records': [for (final r in records) r.toJson()],
  };

  static Archive fromJson(Object? json) {
    if (json is! Map || json['format'] != 'epod-archive-v1') {
      throw const FormatException('Not an ePOD archive.');
    }
    try {
      return Archive(
        shipments: [
          for (final s in json['shipments'] as List<Object?>)
            Shipment.fromJson((s as Map).cast<String, Object?>()),
        ],
        records: [
          for (final r in json['records'] as List<Object?>)
            DeliveryRecord.fromJson((r as Map).cast<String, Object?>()),
        ],
      );
    } on TypeError catch (e) {
      throw FormatException('Malformed archive: $e');
    } on ArgumentError catch (e) {
      throw FormatException('Malformed archive: $e');
    }
  }
}

class ArchiveQuery {
  const ArchiveQuery({this.text = '', this.status, this.from, this.to});

  final String text;
  final ShipmentStatus? status;

  /// Inclusive lower bound on the delivery time (or booking time if not yet
  /// delivered).
  final DateTime? from;

  /// Exclusive upper bound.
  final DateTime? to;
}

class ChainProblem {
  const ChainProblem(this.seq, this.shipmentId, this.message);

  final int seq;
  final String shipmentId;
  final String message;

  @override
  String toString() => 'Record #$seq: $message';
}

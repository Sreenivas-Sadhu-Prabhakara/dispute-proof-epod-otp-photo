/// One attempt at the door — delivered or not — sealed into a record whose
/// hash covers every piece of evidence and the record before it.
///
/// That chain is what makes the archive "dispute-proof" in the only sense an
/// app on one phone can honestly claim: any later change to a delivery —
/// its time, its location, a photo swapped, a signature redrawn, the
/// consignment's own details — breaks the hash, and the archive check says
/// which record and why. It does not stop someone deleting the whole archive.
library;

import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'geo.dart';
import 'shipment.dart';
import 'signature.dart';

enum Outcome { delivered, failed }

enum Condition {
  good('In good order'),
  damaged('Damaged'),
  short('Short / missing items');

  const Condition(this.label);
  final String label;
}

enum Relation {
  consignee('The consignee'),
  family('Family member'),
  colleague('Colleague / staff'),
  security('Security / reception'),
  other('Someone else');

  const Relation(this.label);
  final String label;
}

enum FailReason {
  notAvailable('Nobody available'),
  refused('Refused by recipient'),
  wrongAddress('Address not found / wrong'),
  closed('Premises closed'),
  other('Other');

  const FailReason(this.label);
  final String label;
}

/// The chain starts from this value.
const String genesisHash =
    '0000000000000000000000000000000000000000000000000000000000000000';

String sha256Hex(List<int> bytes) => sha256.convert(bytes).toString();

String sha256OfText(String s) => sha256Hex(utf8.encode(s));

/// A photo kept as a file next to the archive; the record holds its hash.
class PhotoEvidence {
  const PhotoEvidence({
    required this.sha256,
    required this.fileName,
    required this.takenAt,
  });

  final String sha256;
  final String fileName;
  final DateTime takenAt;

  Map<String, Object?> toJson() => {
    'sha256': sha256,
    'file': fileName,
    'takenAt': takenAt.toUtc().toIso8601String(),
  };

  static PhotoEvidence fromJson(Map<String, Object?> j) => PhotoEvidence(
    sha256: j['sha256'] as String,
    fileName: j['file'] as String,
    takenAt: DateTime.parse(j['takenAt'] as String),
  );
}

class DeliveryRecord {
  const DeliveryRecord({
    required this.id,
    required this.seq,
    required this.shipmentId,
    required this.outcome,
    required this.at,
    required this.utcOffsetMinutes,
    required this.fix,
    required this.noFixReason,
    required this.otpVerified,
    required this.otpWaiver,
    required this.receivedBy,
    required this.relation,
    required this.photos,
    required this.signature,
    required this.condition,
    required this.failReason,
    required this.remarks,
    required this.shipmentHash,
    required this.prevHash,
    required this.hash,
  });

  final String id;

  /// Position in the archive-wide chain, from 1.
  final int seq;
  final String shipmentId;
  final Outcome outcome;

  /// The phone's clock when the driver sealed the record (UTC).
  final DateTime at;

  /// The phone's UTC offset at that moment, so the document can show local
  /// time (`+05:30`, `+08:00`) as the people involved saw it.
  final int utcOffsetMinutes;
  final GeoFix? fix;
  final String noFixReason;
  final bool otpVerified;
  final String otpWaiver;
  final String receivedBy;
  final Relation? relation;
  final List<PhotoEvidence> photos;
  final Signature? signature;
  final Condition? condition;
  final FailReason? failReason;
  final String remarks;

  /// SHA-256 of the consignment's booked details at sealing time.
  final String shipmentHash;
  final String prevHash;
  final String hash;

  /// Every field that matters, one per line, in a fixed order.
  String canonicalBody() => [
    'epod-record-v1',
    'id=$id',
    'seq=$seq',
    'shipment=$shipmentId',
    'shipmentHash=$shipmentHash',
    'outcome=${outcome.name}',
    'at=${at.toUtc().toIso8601String()}',
    'utcOffset=$utcOffsetMinutes',
    'fix=${fix?.canonical() ?? '-'}',
    'noFixReason=$noFixReason',
    'otpVerified=$otpVerified',
    'otpWaiver=$otpWaiver',
    'receivedBy=$receivedBy',
    'relation=${relation?.name ?? '-'}',
    for (final p in photos)
      'photo=${p.sha256};${p.takenAt.toUtc().toIso8601String()}',
    'signature=${signature == null ? '-' : sha256OfText(signature!.canonical())}',
    'condition=${condition?.name ?? '-'}',
    'failReason=${failReason?.name ?? '-'}',
    'remarks=$remarks',
  ].map(escapeCanonical).join('\n');

  static String chainHash(String prevHash, String body) =>
      sha256OfText('$prevHash\n$body');

  /// Recomputes the hash from the fields as they are now.
  String recomputeHash() => chainHash(prevHash, canonicalBody());

  /// Local time of [at], e.g. `2026-12-08 14:32 (UTC+05:30)`.
  String get localTime => formatLocal(at, utcOffsetMinutes);

  Map<String, Object?> toJson() => {
    'id': id,
    'seq': seq,
    'shipmentId': shipmentId,
    'outcome': outcome.name,
    'at': at.toUtc().toIso8601String(),
    'utcOffset': utcOffsetMinutes,
    'fix': fix?.toJson(),
    'noFixReason': noFixReason,
    'otpVerified': otpVerified,
    'otpWaiver': otpWaiver,
    'receivedBy': receivedBy,
    'relation': relation?.name,
    'photos': [for (final p in photos) p.toJson()],
    'signature': signature?.toJson(),
    'condition': condition?.name,
    'failReason': failReason?.name,
    'remarks': remarks,
    'shipmentHash': shipmentHash,
    'prevHash': prevHash,
    'hash': hash,
  };

  static DeliveryRecord fromJson(Map<String, Object?> j) {
    Map<String, Object?>? obj(String k) =>
        (j[k] as Map?)?.cast<String, Object?>();
    T? byName<T extends Enum>(List<T> values, String k) =>
        j[k] == null ? null : values.byName(j[k] as String);
    return DeliveryRecord(
      id: j['id'] as String,
      seq: j['seq'] as int,
      shipmentId: j['shipmentId'] as String,
      outcome: Outcome.values.byName(j['outcome'] as String),
      at: DateTime.parse(j['at'] as String),
      utcOffsetMinutes: j['utcOffset'] as int,
      fix: obj('fix') == null ? null : GeoFix.fromJson(obj('fix')!),
      noFixReason: j['noFixReason'] as String,
      otpVerified: j['otpVerified'] as bool,
      otpWaiver: j['otpWaiver'] as String,
      receivedBy: j['receivedBy'] as String,
      relation: byName(Relation.values, 'relation'),
      photos: [
        for (final p in j['photos'] as List<Object?>)
          PhotoEvidence.fromJson((p as Map).cast<String, Object?>()),
      ],
      signature: obj('signature') == null
          ? null
          : Signature.fromJson(obj('signature')!),
      condition: byName(Condition.values, 'condition'),
      failReason: byName(FailReason.values, 'failReason'),
      remarks: j['remarks'] as String,
      shipmentHash: j['shipmentHash'] as String,
      prevHash: j['prevHash'] as String,
      hash: j['hash'] as String,
    );
  }
}

/// `2026-12-08 14:32 (UTC+05:30)` for a UTC instant shown at [offsetMinutes].
String formatLocal(DateTime utc, int offsetMinutes) {
  final t = utc.toUtc().add(Duration(minutes: offsetMinutes));
  String two(int n) => n.toString().padLeft(2, '0');
  final sign = offsetMinutes < 0 ? '-' : '+';
  final off = offsetMinutes.abs();
  return '${t.year}-${two(t.month)}-${two(t.day)} ${two(t.hour)}:${two(t.minute)} '
      '(UTC$sign${two(off ~/ 60)}:${two(off % 60)})';
}

/// What the capture screen holds while the driver is at the door.
class DeliveryDraft {
  DeliveryDraft({this.outcome = Outcome.delivered});

  Outcome outcome;
  bool otpVerified = false;
  String otpWaiver = '';
  String receivedBy = '';
  Relation relation = Relation.consignee;
  final List<PhotoEvidence> photos = [];
  Signature signature = Signature.empty;
  Condition condition = Condition.good;
  FailReason? failReason;
  String remarks = '';
  GeoFix? fix;
  String noFixReason = '';

  static const int maxPhotos = 4;

  /// A reason typed in place of evidence must say something.
  static const int minReasonLength = 5;

  /// What still has to be done before the record can be sealed. Empty means
  /// it can be sealed.
  List<String> missing() {
    final m = <String>[];
    final hasFix = fix != null && fix!.isValid;
    if (!hasFix && noFixReason.trim().length < minReasonLength) {
      m.add('Get a GPS fix, or say why there is none.');
    }
    if (outcome == Outcome.failed) {
      if (failReason == null) m.add('Pick why it could not be delivered.');
      if (failReason == FailReason.other &&
          remarks.trim().length < minReasonLength) {
        m.add('Describe what happened in the remarks.');
      }
      return m;
    }
    if (!otpVerified && otpWaiver.trim().length < minReasonLength) {
      m.add('Verify the recipient\'s OTP, or record why it was not given.');
    }
    if (photos.isEmpty) {
      m.add('Take at least one photo of the delivered goods.');
    }
    if (receivedBy.trim().isEmpty) {
      m.add('Write the name of the person receiving.');
    }
    if (!signature.isPlausible) m.add('Get the recipient\'s signature.');
    if (condition != Condition.good &&
        remarks.trim().length < minReasonLength) {
      m.add('Describe the damage or shortage in the remarks.');
    }
    return m;
  }

  /// Gaps that do not block sealing but weaken the record in a dispute. Shown
  /// to the driver before sealing and printed on the document.
  List<String> weaknesses(DateTime now) {
    final w = <String>[];
    final f = fix;
    if (f == null || !f.isValid) {
      w.add('No GPS location: ${noFixReason.trim()}');
    } else {
      if (f.accuracyM < 0 || f.accuracyM > coarseFixMeters) {
        w.add(
          'GPS accuracy is coarse (${f.accuracyM < 0 ? 'unknown' : '±${f.accuracyM} m'}).',
        );
      }
      if (f.mocked) w.add('The phone reported a mock (simulated) location.');
      final age = now.toUtc().difference(f.at).inMinutes.abs();
      if (age > staleFixMinutes) {
        w.add('GPS reading is $age minutes away from the sealing time.');
      }
    }
    if (outcome == Outcome.delivered) {
      if (!otpVerified) w.add('OTP not verified: ${otpWaiver.trim()}');
      if (relation != Relation.consignee) {
        w.add(
          'Received by ${relation.label.toLowerCase()}, not the consignee.',
        );
      }
    }
    return w;
  }

  static const int coarseFixMeters = 100;
  static const int staleFixMinutes = 10;

  /// Seals the draft into a record chained after [prevHash].
  DeliveryRecord seal({
    required String id,
    required int seq,
    required Shipment shipment,
    required String prevHash,
    required DateTime now,
    required int utcOffsetMinutes,
  }) {
    if (missing().isNotEmpty) {
      throw StateError('Cannot seal: ${missing().join(' ')}');
    }
    final delivered = outcome == Outcome.delivered;
    final hasFix = fix != null && fix!.isValid;
    final unsealed = DeliveryRecord(
      id: id,
      seq: seq,
      shipmentId: shipment.id,
      outcome: outcome,
      at: now.toUtc(),
      utcOffsetMinutes: utcOffsetMinutes,
      fix: hasFix ? fix : null,
      noFixReason: hasFix ? '' : noFixReason.trim(),
      otpVerified: delivered && otpVerified,
      otpWaiver: delivered && !otpVerified ? otpWaiver.trim() : '',
      receivedBy: delivered ? receivedBy.trim() : '',
      relation: delivered ? relation : null,
      photos: List.unmodifiable(photos),
      signature: delivered ? signature : null,
      condition: delivered ? condition : null,
      failReason: delivered ? null : failReason,
      remarks: remarks.trim(),
      shipmentHash: sha256OfText(shipment.canonical()),
      prevHash: prevHash,
      hash: '',
    );
    final hash = DeliveryRecord.chainHash(prevHash, unsealed.canonicalBody());
    return DeliveryRecord.fromJson({...unsealed.toJson(), 'hash': hash});
  }
}

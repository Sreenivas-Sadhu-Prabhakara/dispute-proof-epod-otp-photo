import 'dart:math';

import 'package:flutter/foundation.dart';

import '../domain/archive.dart';
import '../domain/delivery.dart';
import '../domain/otp.dart';
import '../domain/pod_document.dart';
import '../domain/shipment.dart';
import 'archive_repository.dart';

/// Holds the archive the app is showing and writes every change straight to
/// the phone. The rules live in `lib/domain`; this class decides when to save,
/// where ids and codes come from, and which files go to the share sheet.
class EpodStore extends ChangeNotifier {
  EpodStore(this._repo, {Random? rng, DateTime Function()? clock})
    : _rng = rng ?? Random.secure(),
      _clock = clock ?? DateTime.now {
    final (archive, note) = _repo.load();
    _archive = archive;
    loadNote = note;
  }

  final ArchiveRepository _repo;
  final Random _rng;
  final DateTime Function() _clock;

  late Archive _archive;
  Archive get archive => _archive;

  /// Set when the stored archive could not be read at start-up.
  String? loadNote;

  String? _saveError;
  String? get saveError => _saveError;
  bool get isPersistent => _repo.isPersistent;

  int _sequence = 0;
  String _newId(String prefix) {
    _sequence++;
    final stamp = _clock().microsecondsSinceEpoch.toRadixString(36);
    return '$prefix-$stamp-$_sequence';
  }

  Future<void> _commit(Archive next) async {
    _archive = next;
    notifyListeners();
    final ok = await _repo.save(next);
    final error = ok || !_repo.isPersistent
        ? null
        : 'This phone would not store the last change.';
    if (error != _saveError) {
      _saveError = error;
      notifyListeners();
    }
  }

  /// Books a consignment and returns it with its OTP. The code is not kept
  /// anywhere: this is the one chance to send it to the recipient.
  Future<(Shipment, String)?> book(ShipmentDraft draft) async {
    if (draft.validate(takenReferences: _archive.references).isNotEmpty) {
      return null;
    }
    final (code, lock) = OtpLock.issue(
      rng: _rng,
      reference: draft.reference.trim().toUpperCase(),
      now: _clock(),
    );
    final s = draft.build(id: _newId('s'), now: _clock(), otp: lock);
    await _commit(_archive.withShipment(s));
    return (s, code);
  }

  /// Replaces a consignment's code (lost, expired or locked) and returns the
  /// new one. The old code stops working.
  Future<String?> reissueOtp(String shipmentId) async {
    final s = _archive.shipmentById(shipmentId);
    if (s == null || s.status == ShipmentStatus.delivered) return null;
    final (code, lock) = OtpLock.issue(
      rng: _rng,
      reference: s.reference,
      now: _clock(),
    );
    await _commit(_archive.withShipment(s.copyWith(otp: lock)));
    return code;
  }

  /// Checks a code typed at the door. A wrong code is counted and saved at
  /// once; a right one is only spent when the delivery is sealed, so leaving
  /// the screen does not burn it.
  Future<OtpCheck> checkOtp(String shipmentId, String entered) async {
    final s = _archive.shipmentById(shipmentId)!;
    final result = s.otp.check(entered, reference: s.reference, now: _clock());
    if (result.outcome == OtpOutcome.wrong) {
      await _commit(_archive.withShipment(s.copyWith(otp: result.lock)));
    }
    return result;
  }

  /// Hashes and keeps a photo; the evidence entry goes into the draft.
  Future<PhotoEvidence?> addPhoto(Uint8List bytes) async {
    final hash = sha256Hex(bytes);
    final name = 'pod-${hash.substring(0, 20)}.jpg';
    if (!await _repo.storePhoto(name, bytes)) return null;
    return PhotoEvidence(
      sha256: hash,
      fileName: name,
      takenAt: _clock().toUtc(),
    );
  }

  Future<Uint8List?> readPhoto(String fileName) => _repo.readPhoto(fileName);

  /// Seals the draft into the chain. [verifiedLock] is the lock returned by a
  /// successful [checkOtp]; the draft's `otpVerified` is only believed if it
  /// is there and matches the consignment's current code.
  Future<DeliveryRecord> seal(
    String shipmentId,
    DeliveryDraft draft, {
    OtpLock? verifiedLock,
  }) async {
    final s = _archive.shipmentById(shipmentId)!;
    final otpOk =
        verifiedLock != null &&
        verifiedLock.usedAt != null &&
        verifiedLock.hash == s.otp.hash;
    draft.otpVerified = draft.outcome == Outcome.delivered && otpOk;
    final now = _clock();
    final record = draft.seal(
      id: _newId('r'),
      seq: _archive.nextSeq,
      shipment: s,
      prevHash: _archive.lastHash,
      now: now,
      utcOffsetMinutes: now.timeZoneOffset.inMinutes,
    );
    final updated = draft.otpVerified ? s.copyWith(otp: verifiedLock) : s;
    await _commit(_archive.withRecord(record, updated: updated));
    return record;
  }

  /// Weaknesses recomputed from a sealed record, for the document.
  List<String> weaknessesOf(DeliveryRecord r) {
    final d = DeliveryDraft(outcome: r.outcome)
      ..otpVerified = r.otpVerified
      ..otpWaiver = r.otpWaiver
      ..relation = r.relation ?? Relation.consignee
      ..fix = r.fix
      ..noFixReason = r.noFixReason;
    return d.weaknesses(r.at);
  }

  /// Re-walks the chain and re-hashes every photo on disk.
  Future<List<ChainProblem>> verifyArchive() async {
    final names = [
      for (final r in _archive.records) ...r.photos.map((p) => p.fileName),
    ];
    return _archive.verify(photoHashes: await _repo.hashPhotos(names));
  }

  /// The POD document, the signature and the photos, ready for the share
  /// sheet, plus the email text.
  Future<({String subject, String body, List<String> files})> podPackage(
    DeliveryRecord r,
  ) async {
    final s = _archive.shipmentById(r.shipmentId)!;
    final weak = weaknessesOf(r);
    final mail = podEmail(s, r, weak);
    final files = <String>[];
    final doc = await _repo.writeShareFile(
      'POD-${s.reference.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_')}-${r.seq}.html',
      podHtml(s, r, weak),
    );
    if (doc != null) files.add(doc);
    for (final p in r.photos) {
      final path = _repo.photoPath(p.fileName);
      if (path != null) files.add(path);
    }
    return (subject: mail.subject, body: mail.body, files: files);
  }

  Future<String?> exportCsv() =>
      _repo.writeShareFile('epod-archive.csv', archiveCsv(_archive));

  /// Empties the archive on this phone. There is no copy anywhere else.
  Future<void> deleteEverything() async {
    await _repo.clear();
    _archive = Archive.empty;
    notifyListeners();
  }
}

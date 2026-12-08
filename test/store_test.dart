import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:epod/data/archive_repository.dart';
import 'package:epod/data/epod_store.dart';
import 'package:epod/domain/delivery.dart';
import 'package:epod/domain/otp.dart';
import 'package:epod/domain/shipment.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  late MemoryArchiveRepository repo;
  late EpodStore store;
  var now = t0;

  setUp(() {
    now = t0;
    repo = MemoryArchiveRepository();
    store = EpodStore(repo, rng: Random(1), clock: () => now);
  });

  Future<(Shipment, String)> book() async => (await store.book(draft()))!;

  test('booking issues a code that the stored lock accepts', () async {
    final (s, code) = await book();
    expect(store.archive.shipments.single.id, s.id);
    expect(
      s.otp.check(code, reference: s.reference, now: now).outcome,
      OtpOutcome.verified,
    );
    expect(await store.book(draft()), isNull, reason: 'duplicate tracking no.');
  });

  test(
    'a wrong code is counted and kept; a right one is not spent early',
    () async {
      final (s, code) = await book();
      final wrong = code == '000000' ? '111111' : '000000';
      expect((await store.checkOtp(s.id, wrong)).outcome, OtpOutcome.wrong);
      expect(store.archive.shipmentById(s.id)!.otp.failedAttempts, 1);
      final ok = await store.checkOtp(s.id, code);
      expect(ok.outcome, OtpOutcome.verified);
      expect(store.archive.shipmentById(s.id)!.otp.usedAt, isNull);
    },
  );

  test('a reissued code replaces the old one', () async {
    final (s, code) = await book();
    final fresh = (await store.reissueOtp(s.id))!;
    if (fresh != code) {
      expect((await store.checkOtp(s.id, code)).outcome, OtpOutcome.wrong);
    }
    expect((await store.checkOtp(s.id, fresh)).outcome, OtpOutcome.verified);
  });

  test('sealing a verified delivery spends the code and closes it', () async {
    final (s, code) = await book();
    final check = await store.checkOtp(s.id, code);
    final photo = (await store.addPhoto(Uint8List.fromList([1, 2, 3])))!;
    expect(photo.sha256, sha256Hex([1, 2, 3]));
    final d = fullDraft();
    d.photos
      ..clear()
      ..add(photo);
    now = t0.add(const Duration(hours: 2));
    final r = await store.seal(s.id, d, verifiedLock: check.lock);
    expect(r.otpVerified, isTrue);
    final after = store.archive.shipmentById(s.id)!;
    expect(after.status, ShipmentStatus.delivered);
    expect(after.otp.usedAt, isNotNull);
    expect(await store.reissueOtp(s.id), isNull);
    expect(await store.verifyArchive(), isEmpty);

    repo.photos[photo.fileName] = Uint8List.fromList([9, 9, 9]);
    expect((await store.verifyArchive()).single.message, contains('altered'));
  });

  test('"verified" without the lock that proves it is not believed', () async {
    final (s, _) = await book();
    final d = fullDraft()..otpWaiver = 'Recipient phone dead';
    final r = await store.seal(s.id, d); // draft claims verified, no lock
    expect(r.otpVerified, isFalse);
    expect(r.otpWaiver, 'Recipient phone dead');
  });

  test('the POD package carries the document and the email', () async {
    final (s, _) = await book();
    final r = await store.seal(
      s.id,
      fullDraft()..otpWaiver = 'No phone with recipient',
    );
    final pkg = await store.podPackage(r);
    expect(pkg.subject, startsWith('POD AWB-1001: Delivered'));
    expect(pkg.body, contains('NOT verified'));
    expect(repo.shared.keys.single, 'POD-AWB-1001-1.html');
    expect(repo.shared.values.single, contains(r.hash));
  });

  test('the file repository writes atomically and reads back', () async {
    final dir = await Directory.systemTemp.createTemp('epod-test');
    addTearDown(() => dir.delete(recursive: true));
    final fileRepo = FileArchiveRepository(dir);
    final a = EpodStore(fileRepo, rng: Random(2), clock: () => t0);
    final (s, _) = (await a.book(draft()))!;
    final photo = (await a.addPhoto(Uint8List.fromList([4, 5, 6])))!;
    await a.seal(
      s.id,
      fullDraft()
        ..photos.clear()
        ..photos.add(photo)
        ..otpWaiver = 'Recipient phone dead',
    );
    expect(a.saveError, isNull);
    expect(File('${dir.path}/archive.json.tmp').existsSync(), isFalse);

    final b = EpodStore(FileArchiveRepository(dir));
    expect(b.archive.records, hasLength(1));
    expect(await b.verifyArchive(), isEmpty);
    expect(fileRepo.photoPath(photo.fileName), isNotNull);
    expect(await b.exportCsv(), endsWith('epod-archive.csv'));
  });

  test('an unreadable archive is moved aside, never overwritten', () async {
    final dir = await Directory.systemTemp.createTemp('epod-test');
    addTearDown(() => dir.delete(recursive: true));
    File('${dir.path}/archive.json').writeAsStringSync('{not json');
    final s = EpodStore(FileArchiveRepository(dir));
    expect(s.archive.shipments, isEmpty);
    expect(s.loadNote, contains('archive.unreadable-'));
    final kept = dir.listSync().whereType<File>().where(
      (f) => f.path.contains('unreadable'),
    );
    expect(kept.single.readAsStringSync(), '{not json');
  });
}

import 'dart:math';

import 'package:epod/domain/money.dart';
import 'package:epod/domain/otp.dart';
import 'package:epod/domain/shipment.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  group('GSTIN', () {
    test('accepts a GSTIN whose check character matches', () {
      expect(isValidGstin(goodGstin), isTrue);
      expect(isValidGstin(goodGstin.toLowerCase()), isTrue);
      expect(gstinCheckChar(goodGstin.substring(0, 14)), 'V');
    });

    test('rejects a wrong check character or a typo', () {
      expect(isValidGstin('27AAPFU0939F1ZW'), isFalse);
      expect(isValidGstin('27AAPFU0938F1ZV'), isFalse); // one digit off
      expect(isValidGstin('27AAPFU0939F1YV'), isFalse); // no Z
      expect(isValidGstin('27AAPFU0939F1Z'), isFalse); // short
    });
  });

  test('PH TIN shape: 9 digits plus an optional branch code', () {
    expect(isPlausiblePhTin('123-456-789'), isTrue);
    expect(isPlausiblePhTin('123-456-789-000'), isTrue);
    expect(isPlausiblePhTin('123456789-00000'), isTrue);
    expect(isPlausiblePhTin('12345678'), isFalse);
    expect(isPlausiblePhTin('123-456-789-0'), isFalse);
  });

  test('a complete draft validates and builds with exact value', () {
    final d = draft();
    expect(d.validate(), isEmpty);
    final (s, _) = booked();
    expect(s.reference, 'AWB-1001');
    expect(s.valueMinor, 1250050);
    expect(s.packages, 3);
  });

  test('every required field explains itself when missing', () {
    final errors = ShipmentDraft(packages: '0').validate();
    expect(
      errors.keys,
      containsAll([
        'reference',
        'shipperName',
        'shipperEmail',
        'consigneeName',
        'address',
        'packages',
      ]),
    );
  });

  test('bad tracking numbers, emails, values and tax ids are caught', () {
    expect(draft(ref: 'has space').validate(), contains('reference'));
    expect(
      (draft()..shipperEmail = 'not-an-email').validate(),
      contains('shipperEmail'),
    );
    expect((draft()..value = '12.345').validate(), contains('value'));
    expect((draft()..taxId = '27AAPFU0939F1ZW').validate(), contains('taxId'));
    expect(
      (draft()
            ..docKind = DocKind.phBir
            ..currency = Currency.php
            ..taxId = '123-456-789-000')
          .validate(),
      isEmpty,
    );
  });

  test('a tracking number already in the archive is refused', () {
    expect(
      draft().validate(takenReferences: ['awb-1001']),
      contains('reference'),
    );
  });

  test('canonical form changes when any booked fact changes', () {
    final (s, _) = booked();
    final other = (draft()..address = '13 MG Road, Bengaluru').build(
      id: s.id,
      now: t0,
      otp: s.otp,
    );
    expect(other.canonical(), isNot(s.canonical()));
    // But a new OTP does not change it: codes are reissued by design.
    final (_, lock2) = OtpLock.issue(
      rng: Random(99),
      reference: s.reference,
      now: t0,
    );
    expect(lock2.hash, isNot(s.otp.hash));
    expect(s.copyWith(otp: lock2).canonical(), s.canonical());
  });

  test('a newline typed into a field cannot forge another canonical line', () {
    final (s, _) = booked();
    final forged = (draft()..address = '12 MG Road\nshipper=Someone else')
        .build(id: s.id, now: t0, otp: s.otp);
    expect(
      forged.canonical().split('\n'),
      hasLength(s.canonical().split('\n').length),
    );
  });

  test('JSON round trip', () {
    final (s, _) = booked();
    final back = Shipment.fromJson(s.toJson());
    expect(back.canonical(), s.canonical());
    expect(back.otp.hash, s.otp.hash);
    expect(back.status, ShipmentStatus.pending);
  });
}

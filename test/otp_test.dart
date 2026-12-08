import 'dart:math';

import 'package:epod/domain/otp.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final t0 = DateTime.utc(2026, 12, 8, 9);

  (String, OtpLock) issue() =>
      OtpLock.issue(rng: Random(42), reference: 'AWB-1', now: t0);

  test('a code is six digits and only its salted hash is kept', () {
    final (code, lock) = issue();
    expect(code, matches(RegExp(r'^\d{6}$')));
    expect(lock.salt, hasLength(32));
    expect(lock.hash, hasLength(64));
    expect(lock.toJson().values.map((v) => '$v'), isNot(contains(code)));
    expect(lock.hash, isNot(contains(code)));
  });

  test('the same code on another consignment hashes differently', () {
    final a = hashOtp(code: '123456', salt: 'aa', reference: 'AWB-1');
    final b = hashOtp(code: '123456', salt: 'aa', reference: 'AWB-2');
    expect(a, isNot(b));
  });

  test('the right code verifies and spends the lock', () {
    final (code, lock) = issue();
    final r = lock.check(code, reference: 'AWB-1', now: t0);
    expect(r.outcome, OtpOutcome.verified);
    expect(r.lock.usedAt, t0);
    final again = r.lock.check(code, reference: 'AWB-1', now: t0);
    expect(again.outcome, OtpOutcome.alreadyUsed);
  });

  test('spaces and dashes in a typed code are forgiven', () {
    final (code, lock) = issue();
    final typed = '${code.substring(0, 3)} - ${code.substring(3)}';
    expect(
      lock.check(typed, reference: 'AWB-1', now: t0).outcome,
      OtpOutcome.verified,
    );
  });

  test('a code for another consignment does not verify', () {
    final (code, lock) = issue();
    expect(
      lock.check(code, reference: 'AWB-2', now: t0).outcome,
      OtpOutcome.wrong,
    );
  });

  test('wrong codes count down and then lock, even for the right code', () {
    final (code, lock) = issue();
    final wrong = code == '000000' ? '111111' : '000000';
    var l = lock;
    for (var i = OtpLock.maxAttempts - 1; i >= 0; i--) {
      final r = l.check(wrong, reference: 'AWB-1', now: t0);
      expect(r.outcome, OtpOutcome.wrong);
      expect(r.attemptsLeft, i);
      l = r.lock;
    }
    expect(l.isLocked, isTrue);
    expect(
      l.check(code, reference: 'AWB-1', now: t0).outcome,
      OtpOutcome.locked,
    );
  });

  test('a malformed entry is not counted as an attempt', () {
    final (_, lock) = issue();
    final r = lock.check('12a45', reference: 'AWB-1', now: t0);
    expect(r.outcome, OtpOutcome.malformed);
    expect(r.lock.failedAttempts, 0);
  });

  test('a code expires at the end of its validity window', () {
    final (code, lock) = issue();
    final justBefore = t0.add(
      OtpLock.defaultValidity - const Duration(seconds: 1),
    );
    expect(
      lock.check(code, reference: 'AWB-1', now: justBefore).outcome,
      OtpOutcome.verified,
    );
    expect(
      lock.check(code, reference: 'AWB-1', now: lock.expiresAt).outcome,
      OtpOutcome.expired,
    );
  });

  test('the lock survives a JSON round trip, attempts included', () {
    final (_, lock) = issue();
    final r = lock.check('999999', reference: 'AWB-1', now: t0);
    final back = OtpLock.fromJson(r.lock.toJson());
    expect(back.hash, lock.hash);
    expect(back.failedAttempts, r.lock.failedAttempts);
    expect(back.expiresAt, lock.expiresAt);
  });

  test('constant-time compare is an ordinary equality', () {
    expect(constantTimeEquals('abc', 'abc'), isTrue);
    expect(constantTimeEquals('abc', 'abd'), isFalse);
    expect(constantTimeEquals('abc', 'abcd'), isFalse);
  });
}

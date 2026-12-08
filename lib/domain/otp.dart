/// The one-time code the recipient reads out at the door.
///
/// When a consignment is booked the app makes a random six-digit code, shows
/// it once so the dispatcher can send it to the recipient (by SMS, WhatsApp or
/// on the shipping label — the dispatcher's choice, from their own apps), and
/// keeps only a salted SHA-256 of it. At the door the driver types what the
/// recipient says; a match proves the person who took the parcel had a code
/// only the recipient was given.
///
/// Wrong guesses are counted and the code locks after [OtpLock.maxAttempts],
/// so a driver cannot sit and try all million codes on the doorstep screen.
library;

import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Length of every code. Six digits is what recipients are used to from
/// bank and courier OTPs.
const int otpLength = 6;

/// Makes a fresh code from [rng]. Pass `Random.secure()` in the app; tests
/// pass a seeded generator.
String generateOtp(Random rng) {
  final b = StringBuffer();
  for (var i = 0; i < otpLength; i++) {
    b.write(rng.nextInt(10));
  }
  return b.toString();
}

/// A random 16-byte salt as lowercase hex.
String generateSalt(Random rng) {
  final b = StringBuffer();
  for (var i = 0; i < 16; i++) {
    b.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return b.toString();
}

/// SHA-256 of salt, consignment reference and code. The reference is mixed in
/// so the same code on two consignments never has the same stored hash.
String hashOtp({
  required String code,
  required String salt,
  required String reference,
}) => sha256.convert(utf8.encode('epod-otp|$salt|$reference|$code')).toString();

/// Strips spaces and dashes a person might type (`123 456`, `123-456`).
/// Returns `null` if what is left is not exactly [otpLength] digits.
String? normaliseOtp(String raw) {
  final s = raw.replaceAll(RegExp(r'[\s-]'), '');
  return RegExp('^\\d{$otpLength}\$').hasMatch(s) ? s : null;
}

/// Compares two strings in time that does not depend on where they differ.
bool constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}

/// Outcome of one attempt at the door.
enum OtpOutcome {
  /// The code matched. The lock is now spent.
  verified,

  /// The code did not match; [OtpCheck.attemptsLeft] tells how many remain.
  wrong,

  /// Not six digits. Not counted as an attempt.
  malformed,

  /// Too many wrong codes. Only a fresh code from the dispatcher helps.
  locked,

  /// Past its validity window.
  expired,

  /// Already used for a delivery.
  alreadyUsed,
}

class OtpCheck {
  const OtpCheck(this.outcome, this.lock);

  final OtpOutcome outcome;

  /// The lock after this attempt; persist it, or the attempt count resets.
  final OtpLock lock;

  int get attemptsLeft => lock.attemptsLeft;
}

/// What is stored about a consignment's code: never the code itself.
class OtpLock {
  const OtpLock({
    required this.salt,
    required this.hash,
    required this.issuedAt,
    required this.validFor,
    this.failedAttempts = 0,
    this.usedAt,
  });

  /// Makes a code for [reference] and the lock that checks it. The code is
  /// returned once, here, and is not recoverable from the lock.
  static (String code, OtpLock lock) issue({
    required Random rng,
    required String reference,
    required DateTime now,
    Duration validFor = defaultValidity,
  }) {
    final code = generateOtp(rng);
    final salt = generateSalt(rng);
    return (
      code,
      OtpLock(
        salt: salt,
        hash: hashOtp(code: code, salt: salt, reference: reference),
        issuedAt: now.toUtc(),
        validFor: validFor,
      ),
    );
  }

  /// Wrong codes allowed before the lock closes.
  static const int maxAttempts = 5;

  /// How long a code stays usable unless the dispatcher picks otherwise.
  /// Three days covers a weekend and a missed first attempt.
  static const Duration defaultValidity = Duration(days: 3);

  final String salt;
  final String hash;
  final DateTime issuedAt;
  final Duration validFor;
  final int failedAttempts;
  final DateTime? usedAt;

  int get attemptsLeft => max(0, maxAttempts - failedAttempts);
  bool get isLocked => failedAttempts >= maxAttempts;
  DateTime get expiresAt => issuedAt.add(validFor);
  bool isExpired(DateTime now) => !now.toUtc().isBefore(expiresAt);

  /// Checks what the driver typed for consignment [reference] at [now].
  OtpCheck check(
    String entered, {
    required String reference,
    required DateTime now,
  }) {
    if (usedAt != null) return OtpCheck(OtpOutcome.alreadyUsed, this);
    if (isLocked) return OtpCheck(OtpOutcome.locked, this);
    if (isExpired(now)) return OtpCheck(OtpOutcome.expired, this);
    final code = normaliseOtp(entered);
    if (code == null) return OtpCheck(OtpOutcome.malformed, this);
    final candidate = hashOtp(code: code, salt: salt, reference: reference);
    if (constantTimeEquals(candidate, hash)) {
      return OtpCheck(OtpOutcome.verified, _copy(usedAt: now.toUtc()));
    }
    return OtpCheck(
      OtpOutcome.wrong,
      _copy(failedAttempts: failedAttempts + 1),
    );
  }

  OtpLock _copy({int? failedAttempts, DateTime? usedAt}) => OtpLock(
    salt: salt,
    hash: hash,
    issuedAt: issuedAt,
    validFor: validFor,
    failedAttempts: failedAttempts ?? this.failedAttempts,
    usedAt: usedAt ?? this.usedAt,
  );

  Map<String, Object?> toJson() => {
    'salt': salt,
    'hash': hash,
    'issuedAt': issuedAt.toIso8601String(),
    'validForMinutes': validFor.inMinutes,
    'failedAttempts': failedAttempts,
    'usedAt': usedAt?.toIso8601String(),
  };

  static OtpLock fromJson(Map<String, Object?> j) => OtpLock(
    salt: j['salt'] as String,
    hash: j['hash'] as String,
    issuedAt: DateTime.parse(j['issuedAt'] as String),
    validFor: Duration(minutes: j['validForMinutes'] as int),
    failedAttempts: j['failedAttempts'] as int? ?? 0,
    usedAt: j['usedAt'] == null ? null : DateTime.parse(j['usedAt'] as String),
  );
}

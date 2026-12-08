/// Money handling for the declared value of a consignment.
///
/// Every amount is a whole number of **minor units** held in an `int` — paise
/// for Indian rupees, centavos for Philippine pesos — so a value typed once is
/// printed on the proof of delivery exactly as typed, never as a binary float.
///
/// Pure Dart: nothing in `lib/domain/` imports Flutter.
library;

/// How a currency groups the digits to the left of the decimal point.
enum DigitGrouping {
  /// Last three digits, then groups of two: `12,34,567`.
  indian,

  /// Groups of three: `1,234,567`.
  western,
}

/// The two currencies this app supports. Both have 100 minor units.
enum Currency {
  inr('INR', '₹', DigitGrouping.indian),
  php('PHP', '₱', DigitGrouping.western);

  const Currency(this.code, this.symbol, this.grouping);

  /// ISO 4217 code, e.g. `INR`.
  final String code;

  /// Display symbol, e.g. `₹`.
  final String symbol;

  /// Digit grouping convention used when formatting.
  final DigitGrouping grouping;

  static const int minorUnitsPerMajor = 100;

  /// Parses a stored currency code, falling back to [Currency.inr].
  static Currency fromCode(String? code) {
    for (final c in Currency.values) {
      if (c.code == code) return c;
    }
    return Currency.inr;
  }
}

/// Groups [digits] (a string of `0`-`9` only) according to [grouping].
String groupDigits(String digits, DigitGrouping grouping) {
  if (digits.length <= 3) return digits;
  switch (grouping) {
    case DigitGrouping.western:
      return _groupFromRight(digits, 3);
    case DigitGrouping.indian:
      final last3 = digits.substring(digits.length - 3);
      final rest = digits.substring(0, digits.length - 3);
      return '${_groupFromRight(rest, 2)},$last3';
  }
}

String _groupFromRight(String digits, int size) {
  final out = <String>[];
  var end = digits.length;
  while (end > size) {
    out.insert(0, digits.substring(end - size, end));
    end -= size;
  }
  out.insert(0, digits.substring(0, end));
  return out.join(',');
}

/// Formats [minor] for display with two decimals, e.g. `₹1,20,000.00`.
String formatMoney(int minor, Currency currency) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final major = abs ~/ Currency.minorUnitsPerMajor;
  final frac = (abs % Currency.minorUnitsPerMajor).toString().padLeft(2, '0');
  final grouped = groupDigits(major.toString(), currency.grouping);
  return '${negative ? '-' : ''}${currency.symbol}$grouped.$frac';
}

/// Renders [minor] as a plain decimal string such as `200.00`, for export
/// files that a spreadsheet has to read back as a number.
String minorToDecimalString(int minor) {
  final negative = minor < 0;
  final abs = negative ? -minor : minor;
  final major = abs ~/ Currency.minorUnitsPerMajor;
  final frac = (abs % Currency.minorUnitsPerMajor).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}$major.$frac';
}

/// The largest declared value one consignment may carry: 1,000,000,000.00 in
/// minor units. Bigger is a slipped finger; the cap also keeps a long digit
/// run from overflowing when multiplied up to minor units.
const int maxAmountMinor = 100000000000;

/// Reads a typed amount (`1200`, `1,200`, `1,200.50`, `₹1200`, `₱1200`) and
/// returns minor units, or `null` if it is not a non-negative amount with at
/// most two decimals. A longer fraction is rejected, never rounded.
int? parseMoneyDigits(String raw) {
  var s = raw.trim();
  if (s.startsWith('₹') || s.startsWith('₱')) s = s.substring(1);
  s = s.replaceAll(',', '').trim();
  final match = RegExp(r'^(\d{1,12})(?:\.(\d{1,2}))?$').firstMatch(s);
  if (match == null) return null;
  final major = int.parse(match.group(1)!);
  if (major > maxAmountMinor ~/ Currency.minorUnitsPerMajor) return null;
  final fracText = match.group(2);
  final frac = fracText == null ? 0 : int.parse(fracText.padRight(2, '0'));
  return major * Currency.minorUnitsPerMajor + frac;
}

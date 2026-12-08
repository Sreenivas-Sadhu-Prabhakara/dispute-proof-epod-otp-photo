import 'package:epod/domain/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses typed amounts into exact minor units', () {
    expect(parseMoneyDigits('1200'), 120000);
    expect(parseMoneyDigits('1,200.5'), 120050);
    expect(parseMoneyDigits('₹12,500.50'), 1250050);
    expect(parseMoneyDigits('₱99.99'), 9999);
    expect(parseMoneyDigits('0.10'), 10);
  });

  test('rejects what is not an amount instead of rounding it', () {
    for (final bad in ['', 'abc', '1.234', '-5', '1.2.3', '12 00']) {
      expect(parseMoneyDigits(bad), isNull, reason: bad);
    }
    expect(parseMoneyDigits('1000000001'), isNull); // above the cap
  });

  test('formats with the right grouping per currency', () {
    expect(formatMoney(1250050, Currency.inr), '₹12,500.50');
    expect(formatMoney(1234567800, Currency.inr), '₹1,23,45,678.00');
    expect(formatMoney(1234567800, Currency.php), '₱12,345,678.00');
    expect(minorToDecimalString(5), '0.05');
  });
}

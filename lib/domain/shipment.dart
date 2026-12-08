/// A consignment booked for delivery, and the checks on what is typed for it.
library;

import 'money.dart';
import 'otp.dart';

/// Which paper the proof of delivery is attached to. It changes the wording
/// on the document and which tax identifier the form asks for; it does not
/// turn the POD into a tax document.
enum DocKind {
  /// India: goods moving against a GST tax invoice or a delivery challan
  /// (CGST Rules 2017, rule 55).
  inGst('IN', 'Tax invoice / delivery challan no.', 'Consignor GSTIN'),

  /// Philippines: goods moving against a sales invoice or a delivery receipt.
  phBir('PH', 'Sales invoice / delivery receipt no.', 'Consignor TIN'),

  /// No tax paper referenced.
  none('', 'Shipper reference', '');

  const DocKind(this.market, this.referenceLabel, this.taxIdLabel);

  final String market;
  final String referenceLabel;
  final String taxIdLabel;

  static DocKind fromName(String? name) => DocKind.values.firstWhere(
    (k) => k.name == name,
    orElse: () => DocKind.none,
  );
}

enum ShipmentStatus { pending, attempted, delivered }

class Shipment {
  const Shipment({
    required this.id,
    required this.reference,
    required this.createdAt,
    required this.shipperName,
    required this.shipperEmail,
    required this.consigneeName,
    required this.consigneePhone,
    required this.address,
    required this.contents,
    required this.packages,
    required this.valueMinor,
    required this.currency,
    required this.docKind,
    required this.docNumber,
    required this.taxId,
    required this.otp,
    this.status = ShipmentStatus.pending,
  });

  final String id;

  /// The airway bill / tracking number the driver and the shipper both use.
  final String reference;
  final DateTime createdAt;
  final String shipperName;
  final String shipperEmail;
  final String consigneeName;
  final String consigneePhone;
  final String address;
  final String contents;
  final int packages;

  /// Declared value in minor units; 0 if not declared.
  final int valueMinor;
  final Currency currency;
  final DocKind docKind;

  /// Invoice, challan or delivery-receipt number the goods travel against.
  final String docNumber;

  /// GSTIN or TIN of the consignor, as typed (normalised to upper case).
  final String taxId;
  final OtpLock otp;
  final ShipmentStatus status;

  Shipment copyWith({OtpLock? otp, ShipmentStatus? status}) => Shipment(
    id: id,
    reference: reference,
    createdAt: createdAt,
    shipperName: shipperName,
    shipperEmail: shipperEmail,
    consigneeName: consigneeName,
    consigneePhone: consigneePhone,
    address: address,
    contents: contents,
    packages: packages,
    valueMinor: valueMinor,
    currency: currency,
    docKind: docKind,
    docNumber: docNumber,
    taxId: taxId,
    otp: otp ?? this.otp,
    status: status ?? this.status,
  );

  /// The booked facts, in a fixed order, for the delivery record's hash. The
  /// OTP lock and status are left out: they change by design.
  String canonical() => [
    'ref=$reference',
    'created=${createdAt.toUtc().toIso8601String()}',
    'shipper=$shipperName',
    'shipperEmail=$shipperEmail',
    'consignee=$consigneeName',
    'phone=$consigneePhone',
    'address=$address',
    'contents=$contents',
    'packages=$packages',
    'value=$valueMinor ${currency.code}',
    'doc=${docKind.name}:$docNumber',
    'taxId=$taxId',
  ].map(escapeCanonical).join('\n');

  Map<String, Object?> toJson() => {
    'id': id,
    'reference': reference,
    'createdAt': createdAt.toUtc().toIso8601String(),
    'shipperName': shipperName,
    'shipperEmail': shipperEmail,
    'consigneeName': consigneeName,
    'consigneePhone': consigneePhone,
    'address': address,
    'contents': contents,
    'packages': packages,
    'valueMinor': valueMinor,
    'currency': currency.code,
    'docKind': docKind.name,
    'docNumber': docNumber,
    'taxId': taxId,
    'otp': otp.toJson(),
    'status': status.name,
  };

  static Shipment fromJson(Map<String, Object?> j) => Shipment(
    id: j['id'] as String,
    reference: j['reference'] as String,
    createdAt: DateTime.parse(j['createdAt'] as String),
    shipperName: j['shipperName'] as String,
    shipperEmail: j['shipperEmail'] as String,
    consigneeName: j['consigneeName'] as String,
    consigneePhone: j['consigneePhone'] as String,
    address: j['address'] as String,
    contents: j['contents'] as String,
    packages: j['packages'] as int,
    valueMinor: j['valueMinor'] as int,
    currency: Currency.fromCode(j['currency'] as String?),
    docKind: DocKind.fromName(j['docKind'] as String?),
    docNumber: j['docNumber'] as String,
    taxId: j['taxId'] as String,
    otp: OtpLock.fromJson((j['otp'] as Map).cast<String, Object?>()),
    status: ShipmentStatus.values.byName(j['status'] as String),
  );
}

/// Backslash-escapes newlines and backslashes so every canonical field stays
/// on one line, whatever the user typed.
String escapeCanonical(String s) =>
    s.replaceAll(r'\', r'\\').replaceAll('\n', r'\n').replaceAll('\r', r'\r');

/// What the booking form holds before it becomes a [Shipment].
class ShipmentDraft {
  ShipmentDraft({
    this.reference = '',
    this.shipperName = '',
    this.shipperEmail = '',
    this.consigneeName = '',
    this.consigneePhone = '',
    this.address = '',
    this.contents = '',
    this.packages = '1',
    this.value = '',
    this.currency = Currency.inr,
    this.docKind = DocKind.none,
    this.docNumber = '',
    this.taxId = '',
  });

  String reference;
  String shipperName;
  String shipperEmail;
  String consigneeName;
  String consigneePhone;
  String address;
  String contents;
  String packages;
  String value;
  Currency currency;
  DocKind docKind;
  String docNumber;
  String taxId;

  /// Field name → what is wrong with it. Empty when the draft can be booked.
  Map<String, String> validate({Iterable<String> takenReferences = const []}) {
    final e = <String, String>{};
    final ref = reference.trim();
    if (ref.isEmpty) {
      e['reference'] = 'Give the consignment a tracking number.';
    } else if (!RegExp(r'^[A-Za-z0-9/_.-]{3,40}$').hasMatch(ref)) {
      e['reference'] = 'Use 3–40 letters, digits, / - _ or . (no spaces).';
    } else if (takenReferences.any(
      (t) => t.toUpperCase() == ref.toUpperCase(),
    )) {
      e['reference'] = 'That tracking number is already in the archive.';
    }
    if (shipperName.trim().isEmpty) e['shipperName'] = 'Who is the shipper?';
    if (!isPlausibleEmail(shipperEmail.trim())) {
      e['shipperEmail'] = 'The POD is emailed here — enter a valid address.';
    }
    if (consigneeName.trim().isEmpty) {
      e['consigneeName'] = 'Who should receive it?';
    }
    if (consigneePhone.trim().isNotEmpty &&
        !RegExp(r'^\+?[0-9 ()-]{7,20}$').hasMatch(consigneePhone.trim())) {
      e['consigneePhone'] = 'Digits only, with an optional leading +.';
    }
    if (address.trim().isEmpty) e['address'] = 'Where is it going?';
    final p = int.tryParse(packages.trim());
    if (p == null || p < 1 || p > 9999) {
      e['packages'] = 'A whole number of packages, 1 or more.';
    }
    if (value.trim().isNotEmpty && parseMoneyDigits(value) == null) {
      e['value'] = 'Write it like 1200 or 1,200.50';
    }
    final id = taxId.trim().toUpperCase();
    if (id.isNotEmpty) {
      if (docKind == DocKind.inGst && !isValidGstin(id)) {
        e['taxId'] =
            'Not a valid GSTIN (15 characters, check digit must match).';
      } else if (docKind == DocKind.phBir && !isPlausiblePhTin(id)) {
        e['taxId'] = 'A TIN has 9 digits, plus a 3- or 5-digit branch code.';
      }
    }
    return e;
  }

  /// Builds the shipment. Call only when [validate] came back empty.
  Shipment build({
    required String id,
    required DateTime now,
    required OtpLock otp,
  }) {
    assert(validate().isEmpty, 'build() on an invalid draft');
    return Shipment(
      id: id,
      reference: reference.trim().toUpperCase(),
      createdAt: now.toUtc(),
      shipperName: shipperName.trim(),
      shipperEmail: shipperEmail.trim(),
      consigneeName: consigneeName.trim(),
      consigneePhone: consigneePhone.trim(),
      address: address.trim(),
      contents: contents.trim(),
      packages: int.parse(packages.trim()),
      valueMinor: value.trim().isEmpty ? 0 : parseMoneyDigits(value)!,
      currency: currency,
      docKind: docKind,
      docNumber: docNumber.trim(),
      taxId: docKind == DocKind.none ? '' : taxId.trim().toUpperCase(),
      otp: otp,
    );
  }
}

bool isPlausibleEmail(String s) =>
    RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(s);

const String _b36 = '0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ';

/// Checks a GSTIN's shape (state code, PAN, entity number, `Z`, check
/// character) and its check character, which is a Luhn-style mod-36 sum over
/// the first 14 characters.
bool isValidGstin(String raw) {
  final g = raw.trim().toUpperCase();
  if (!RegExp(
    r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$',
  ).hasMatch(g)) {
    return false;
  }
  return g[14] == gstinCheckChar(g.substring(0, 14));
}

/// The check character for the first 14 characters of a GSTIN.
String gstinCheckChar(String first14) {
  var sum = 0;
  for (var i = 0; i < 14; i++) {
    final a = _b36.indexOf(first14[i]) * (i.isOdd ? 2 : 1);
    sum += a ~/ 36 + a % 36;
  }
  return _b36[(36 - sum % 36) % 36];
}

/// Philippine TIN: 9 digits, optionally followed by a 3- or 5-digit branch
/// code, with or without dashes. Shape only — there is no public check digit
/// rule this app relies on.
bool isPlausiblePhTin(String raw) {
  final d = raw.replaceAll(RegExp(r'[\s-]'), '');
  return RegExp(r'^\d{9}(\d{3}|\d{5})?$').hasMatch(d);
}

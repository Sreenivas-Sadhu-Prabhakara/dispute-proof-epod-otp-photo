import 'dart:math';

import 'package:epod/domain/delivery.dart';
import 'package:epod/domain/geo.dart';
import 'package:epod/domain/money.dart';
import 'package:epod/domain/otp.dart';
import 'package:epod/domain/shipment.dart';
import 'package:epod/domain/signature.dart';

final DateTime t0 = DateTime.utc(2026, 12, 8, 9, 0);

/// A valid GSTIN (the widely published example form).
const String goodGstin = '27AAPFU0939F1ZV';

ShipmentDraft draft({String ref = 'AWB-1001'}) => ShipmentDraft(
  reference: ref,
  shipperName: 'Kaveri Traders',
  shipperEmail: 'dispatch@example.com',
  consigneeName: 'Ramesh Kumar',
  consigneePhone: '+91 98450 00000',
  address: '12 MG Road, Bengaluru',
  contents: 'Cartons of tea',
  packages: '3',
  value: '12,500.50',
  currency: Currency.inr,
  docKind: DocKind.inGst,
  docNumber: 'DC/2026/0042',
  taxId: goodGstin,
);

/// A shipment plus the code that opens its lock.
(Shipment, String) booked({String ref = 'AWB-1001', String id = 's1'}) {
  final (code, lock) = OtpLock.issue(
    rng: Random(7),
    reference: ref.toUpperCase(),
    now: t0,
  );
  return (draft(ref: ref).build(id: id, now: t0, otp: lock), code);
}

GeoFix fix({int acc = 8, DateTime? at, bool mocked = false}) => GeoFix(
  latE6: 12971600,
  lonE6: 77594600,
  accuracyM: acc,
  at: at ?? t0,
  mocked: mocked,
);

Signature scribble() {
  var s = const Signature(strokes: [], width: 300, height: 200);
  s = s.addPoint(const SigPoint(10, 100), newStroke: true);
  for (var x = 20; x <= 200; x += 10) {
    s = s.addPoint(SigPoint(x, 100 + (x % 40) - 20), newStroke: false);
  }
  return s;
}

PhotoEvidence photo(String sha) =>
    PhotoEvidence(sha256: sha, fileName: 'pod-$sha.jpg', takenAt: t0);

/// A delivered draft with every piece of evidence present.
DeliveryDraft fullDraft() => DeliveryDraft()
  ..otpVerified = true
  ..receivedBy = 'Ramesh Kumar'
  ..photos.add(photo('a' * 64))
  ..signature = scribble()
  ..fix = fix();

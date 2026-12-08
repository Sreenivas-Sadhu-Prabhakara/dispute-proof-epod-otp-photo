import 'package:epod/domain/archive.dart';
import 'package:epod/domain/delivery.dart';
import 'package:epod/domain/pod_document.dart';
import 'package:epod/domain/shipment.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  final (s, _) = booked();
  DeliveryRecord seal(DeliveryDraft d) => d.seal(
    id: 'r1',
    seq: 1,
    shipment: s,
    prevHash: genesisHash,
    now: t0,
    utcOffsetMinutes: 330,
  );

  test('the document carries every piece of evidence', () {
    final r = seal(fullDraft());
    final html = podHtml(s, r, const []);
    expect(html, contains('<title>Proof of delivery — AWB-1001</title>'));
    expect(html, contains('Tax invoice / delivery challan no.'));
    expect(html, contains('DC/2026/0042'));
    expect(html, contains(goodGstin));
    expect(html, contains('₹12,500.50'));
    expect(html, contains('2026-12-08 14:30 (UTC+05:30)'));
    expect(html, contains('12.971600, 77.594600 (±8 m)'));
    expect(html, contains('verified at the door'));
    expect(html, contains('<svg class="sig"'));
    expect(html, contains('a' * 64));
    expect(html, contains(r.hash));
    expect(html, contains('rule 55'));
    expect(html, contains('section 3A'));
  });

  test('typed text is escaped, never injected', () {
    final (evil, _) = booked();
    final d = fullDraft()..receivedBy = '<script>alert(1)</script>';
    final r = d.seal(
      id: 'r1',
      seq: 1,
      shipment: evil,
      prevHash: genesisHash,
      now: t0,
      utcOffsetMinutes: 330,
    );
    final html = podHtml(evil, r, const []);
    expect(html, isNot(contains('<script>')));
    expect(html, contains('&lt;script&gt;'));
  });

  test('weaknesses appear on the document and in the email', () {
    final d = fullDraft()
      ..otpVerified = false
      ..otpWaiver = 'Recipient phone dead';
    final r = seal(d);
    final weak = d.weaknesses(t0);
    expect(podHtml(s, r, weak), contains('Noted at the door'));
    final mail = podEmail(s, r, weak);
    expect(
      mail.subject,
      'POD AWB-1001: Delivered 2026-12-08 14:30 (UTC+05:30)',
    );
    expect(mail.body, contains('NOT verified — Recipient phone dead'));
    expect(mail.body, contains('Dear Kaveri Traders'));
    expect(mail.body, contains(r.hash));
  });

  test('a failed attempt reads as one', () {
    final d = DeliveryDraft(outcome: Outcome.failed)
      ..fix = fix()
      ..failReason = FailReason.refused;
    final r = seal(d);
    expect(podHtml(s, r, const []), contains('Delivery attempt — AWB-1001'));
    expect(podEmail(s, r, const []).body, contains('could not be delivered'));
    expect(podEmail(s, r, const []).subject, contains('Not delivered'));
  });

  test('the legal note is honest per market', () {
    expect(legalNote(DocKind.inGst), contains('not an electronic signature'));
    expect(legalNote(DocKind.phBir), contains('Republic Act No. 8792'));
    expect(legalNote(DocKind.none), contains('not a tax document'));
  });

  test('CSV: one row per consignment, quoted and formula-safe', () {
    final (s2, _) = booked(ref: 'AWB-2', id: 's2');
    final evil = (draft(
      ref: 'AWB-3',
    )..consigneeName = '=HYPERLINK("x")').build(id: 's3', now: t0, otp: s2.otp);
    var a = Archive.empty.withShipment(s).withShipment(evil);
    a = a.withRecord(seal(fullDraft()), updated: s);
    final lines = archiveCsv(a).trimRight().split('\r\n');
    expect(lines, hasLength(3));
    expect(lines[0], startsWith('tracking_no,booked_utc'));
    expect(lines[1], contains('AWB-1001'));
    expect(lines[1], contains('12500.50,INR,delivered,1'));
    expect(lines[1], contains('12.971600,77.594600,8,1,'));
    expect(lines[2], contains('"\'=HYPERLINK(""x"")"'));
  });
}

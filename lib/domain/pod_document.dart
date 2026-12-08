/// The proof-of-delivery document the shipper receives, the email that
/// carries it, and the CSV export of the archive.
///
/// The document is one self-contained HTML file: the signature is drawn
/// inline as SVG, the photos travel as attachments next to it and are named
/// with their hashes here, so the shipper can check each one themselves.
library;

import 'archive.dart';
import 'delivery.dart';
import 'money.dart';
import 'shipment.dart';

String htmlEscape(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;')
    .replaceAll("'", '&#39;');

/// What the document says it is evidence for, by market.
String legalNote(DocKind kind) => switch (kind) {
  DocKind.inGst =>
    'This proof of delivery records receipt of goods that moved under the '
        'tax invoice or delivery challan named above (CGST Rules 2017, '
        'rule 55 for delivery challans). It is not itself a tax invoice. The '
        'drawn signature is an electronic record of acceptance; it is not an '
        'electronic signature by one of the techniques notified under '
        'section 3A of the Information Technology Act, 2000.',
  DocKind.phBir =>
    'This proof of delivery records receipt of goods that moved under the '
        'sales invoice or delivery receipt named above. It is not itself an '
        'invoice. The drawn signature is an electronic signature in the sense '
        'of the Electronic Commerce Act of 2000 (Republic Act No. 8792); '
        'whether it suffices for a given purpose is for the parties to judge.',
  DocKind.none =>
    'This proof of delivery is a record of handover. It is not a tax '
        'document.',
};

String podTitle(Shipment s, DeliveryRecord r) => r.outcome == Outcome.delivered
    ? 'Proof of delivery — ${s.reference}'
    : 'Delivery attempt — ${s.reference}';

/// The email the driver's phone hands to the mail app.
({String subject, String body}) podEmail(
  Shipment s,
  DeliveryRecord r,
  List<String> weaknesses,
) {
  final b = StringBuffer()
    ..writeln('Dear ${s.shipperName},')
    ..writeln();
  if (r.outcome == Outcome.delivered) {
    b.writeln(
      'Consignment ${s.reference} for ${s.consigneeName} was delivered on '
      '${r.localTime} and received by ${r.receivedBy} '
      '(${r.relation?.label.toLowerCase()}).',
    );
    b.writeln('Condition: ${r.condition?.label}.');
  } else {
    b.writeln(
      'Consignment ${s.reference} for ${s.consigneeName} could not be '
      'delivered on ${r.localTime}: ${r.failReason?.label}.',
    );
  }
  if (r.remarks.isNotEmpty) b.writeln('Remarks: ${r.remarks}');
  b
    ..writeln()
    ..writeln('OTP: ${_otpLine(r)}')
    ..writeln('Location: ${_locationLine(r)}')
    ..writeln('Photos attached: ${r.photos.length}');
  if (weaknesses.isNotEmpty) {
    b.writeln();
    b.writeln('Noted at the door:');
    for (final w in weaknesses) {
      b.writeln('- $w');
    }
  }
  b
    ..writeln()
    ..writeln('Record #${r.seq}, SHA-256 ${r.hash}')
    ..writeln('The attached POD document lists the hash of every photo.');
  final verb = r.outcome == Outcome.delivered ? 'Delivered' : 'Not delivered';
  return (
    subject: 'POD ${s.reference}: $verb ${r.localTime}',
    body: b.toString(),
  );
}

String _otpLine(DeliveryRecord r) => r.outcome != Outcome.delivered
    ? 'not applicable (not delivered)'
    : r.otpVerified
    ? 'verified at the door'
    : 'NOT verified — ${r.otpWaiver}';

String _locationLine(DeliveryRecord r) => r.fix == null
    ? 'none — ${r.noFixReason}'
    : '${r.fix!.describe()}${r.fix!.mocked ? ' [mock location reported]' : ''}';

/// The POD document as a standalone HTML page.
String podHtml(Shipment s, DeliveryRecord r, List<String> weaknesses) {
  final e = htmlEscape;
  String row(String k, String v) => '<tr><th>${e(k)}</th><td>${e(v)}</td></tr>';
  final title = podTitle(s, r);
  final b = StringBuffer()
    ..writeln('<!doctype html><html lang="en"><head><meta charset="utf-8">')
    ..writeln(
      '<meta name="viewport" content="width=device-width, initial-scale=1">',
    )
    ..writeln('<title>${e(title)}</title><style>')
    ..writeln(
      'body{font:15px/1.45 system-ui,sans-serif;max-width:760px;margin:24px auto;padding:0 16px;color:#111}'
      'table{border-collapse:collapse;width:100%;margin:8px 0 20px}'
      'th,td{text-align:left;vertical-align:top;padding:6px 8px;border-bottom:1px solid #ddd}'
      'th{width:38%;color:#444;font-weight:600}code{font-size:12px;word-break:break-all}'
      '.warn{background:#fff4e5;border-left:4px solid #b45309;padding:8px 12px}'
      '.sig{border:1px solid #ccc;border-radius:6px;max-width:100%;height:auto}',
    )
    ..writeln('</style></head><body>')
    ..writeln('<h1>${e(title)}</h1>')
    ..writeln('<h2>Consignment</h2><table>')
    ..writeln(row('Tracking no.', s.reference))
    ..writeln(row('Shipper', '${s.shipperName} <${s.shipperEmail}>'));
  if (s.docKind != DocKind.none || s.docNumber.isNotEmpty) {
    b.writeln(
      row(s.docKind.referenceLabel, s.docNumber.isEmpty ? '—' : s.docNumber),
    );
  }
  if (s.taxId.isNotEmpty) b.writeln(row(s.docKind.taxIdLabel, s.taxId));
  b
    ..writeln(row('Consignee', s.consigneeName))
    ..writeln(row('Address', s.address));
  if (s.consigneePhone.isNotEmpty) b.writeln(row('Phone', s.consigneePhone));
  b
    ..writeln(row('Contents', s.contents.isEmpty ? '—' : s.contents))
    ..writeln(row('Packages', '${s.packages}'));
  if (s.valueMinor > 0) {
    b.writeln(row('Declared value', formatMoney(s.valueMinor, s.currency)));
  }
  b
    ..writeln(row('Booked', formatLocal(s.createdAt, r.utcOffsetMinutes)))
    ..writeln('</table><h2>At the door</h2><table>')
    ..writeln(
      row(
        'Outcome',
        r.outcome == Outcome.delivered
            ? 'Delivered'
            : 'Not delivered — ${r.failReason?.label}',
      ),
    )
    ..writeln(row('Time (phone clock)', r.localTime))
    ..writeln(row('Location', _locationLine(r)));
  if (r.fix != null) {
    b.writeln(
      '<tr><th>Map</th><td><a href="${e(r.fix!.mapLink)}">${e(r.fix!.coordinates)}</a></td></tr>',
    );
    b.writeln(
      row('GPS reading time', formatLocal(r.fix!.at, r.utcOffsetMinutes)),
    );
  }
  if (r.outcome == Outcome.delivered) {
    b
      ..writeln(row('OTP', _otpLine(r)))
      ..writeln(row('Received by', '${r.receivedBy} (${r.relation?.label})'))
      ..writeln(row('Condition', r.condition?.label ?? '—'));
  }
  if (r.remarks.isNotEmpty) b.writeln(row('Remarks', r.remarks));
  b.writeln('</table>');
  if (weaknesses.isNotEmpty) {
    b.writeln('<div class="warn"><strong>Noted at the door</strong><ul>');
    for (final w in weaknesses) {
      b.writeln('<li>${e(w)}</li>');
    }
    b.writeln('</ul></div>');
  }
  if (r.signature != null) {
    b
      ..writeln('<h2>Signature</h2>')
      ..writeln(
        r.signature!.toSvg().replaceFirst(
          '<svg ',
          '<svg class="sig" role="img" aria-label="Recipient signature" ',
        ),
      );
  }
  b.writeln('<h2>Photos (${r.photos.length})</h2>');
  if (r.photos.isEmpty) {
    b.writeln('<p>None taken.</p>');
  } else {
    b.writeln('<table>');
    for (final p in r.photos) {
      b.writeln(
        '<tr><th>${e(p.fileName)}<br><small>${e(formatLocal(p.takenAt, r.utcOffsetMinutes))}</small></th>'
        '<td><code>SHA-256 ${e(p.sha256)}</code></td></tr>',
      );
    }
    b.writeln('</table>');
  }
  b
    ..writeln('<h2>Integrity</h2><table>')
    ..writeln(
      '<tr><th>Record</th><td>#${r.seq}</td></tr>'
      '<tr><th>Record SHA-256</th><td><code>${e(r.hash)}</code></td></tr>'
      '<tr><th>Previous record</th><td><code>${e(r.prevHash)}</code></td></tr>'
      '<tr><th>Consignment SHA-256</th><td><code>${e(r.shipmentHash)}</code></td></tr>',
    )
    ..writeln('</table>')
    ..writeln(
      '<p>Each attached photo can be checked with any SHA-256 tool (for '
      'example <code>shasum -a 256 file.jpg</code> or <code>certutil -hashfile '
      'file.jpg SHA256</code>); the result must equal the hash above. The '
      'record hash chains to the one before it in the sender\'s archive.</p>',
    )
    ..writeln('<p><small>${e(legalNote(s.docKind))}</small></p>')
    ..writeln(
      '<p><small>Generated on the driver\'s phone by Open MSME ePOD. Time is '
      'the phone\'s clock.</small></p>',
    )
    ..writeln('</body></html>');
  return b.toString();
}

String _csvCell(String v) {
  // Leading = + - @ would run as a formula in a spreadsheet; numbers are safe.
  final formula = RegExp(r'^[=+\-@]').hasMatch(v) && num.tryParse(v) == null;
  final safe = formula ? "'$v" : v;
  return safe.contains(RegExp('[",\n\r]'))
      ? '"${safe.replaceAll('"', '""')}"'
      : safe;
}

/// Every consignment with its latest attempt, one row each.
String archiveCsv(Archive a) {
  const header = [
    'tracking_no',
    'booked_utc',
    'shipper',
    'consignee',
    'address',
    'doc_number',
    'declared_value',
    'currency',
    'status',
    'attempts',
    'last_attempt_utc',
    'received_by',
    'otp_verified',
    'latitude',
    'longitude',
    'accuracy_m',
    'photos',
    'record_sha256',
  ];
  final rows = <List<String>>[header];
  for (final s in a.shipments) {
    final rs = a.recordsFor(s.id);
    final r = rs.isEmpty ? null : rs.last;
    rows.add([
      s.reference,
      s.createdAt.toUtc().toIso8601String(),
      s.shipperName,
      s.consigneeName,
      s.address,
      s.docNumber,
      minorToDecimalString(s.valueMinor),
      s.currency.code,
      s.status.name,
      '${rs.length}',
      r?.at.toUtc().toIso8601String() ?? '',
      r?.receivedBy ?? '',
      r == null ? '' : '${r.otpVerified}',
      r?.fix == null ? '' : r!.fix!.coordinates.split(', ')[0],
      r?.fix == null ? '' : r!.fix!.coordinates.split(', ')[1],
      r?.fix == null ? '' : '${r!.fix!.accuracyM}',
      r == null ? '' : '${r.photos.length}',
      r?.hash ?? '',
    ]);
  }
  return '${rows.map((r) => r.map(_csvCell).join(',')).join('\r\n')}\r\n';
}

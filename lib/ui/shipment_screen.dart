import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../domain/delivery.dart';
import '../domain/money.dart';
import '../domain/shipment.dart';
import 'app_scope.dart';
import 'book_screen.dart';
import 'capture_screen.dart';
import 'signature_pad.dart';
import 'theme.dart';

/// One consignment: what was booked, and every attempt to deliver it.
class ShipmentScreen extends StatelessWidget {
  const ShipmentScreen({required this.shipmentId, super.key});

  final String shipmentId;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final s = store.archive.shipmentById(shipmentId);
    if (s == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: Text('Not in the archive.')),
      );
    }
    final records = store.archive.recordsFor(s.id).reversed.toList();
    final open = s.status != ShipmentStatus.delivered;
    final now = DateTime.now();

    void capture(Outcome o) => Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => CaptureScreen(shipmentId: s.id, outcome: o),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: Text(s.reference)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          _Facts([
            ('Consignee', s.consigneeName),
            ('Address', s.address),
            if (s.consigneePhone.isNotEmpty) ('Phone', s.consigneePhone),
            ('Shipper', '${s.shipperName} · ${s.shipperEmail}'),
            if (s.contents.isNotEmpty) ('Contents', s.contents),
            ('Packages', '${s.packages}'),
            if (s.valueMinor > 0)
              ('Declared value', formatMoney(s.valueMinor, s.currency)),
            if (s.docNumber.isNotEmpty) (s.docKind.referenceLabel, s.docNumber),
            if (s.taxId.isNotEmpty) (s.docKind.taxIdLabel, s.taxId),
          ]),
          if (open) ...[
            const SizedBox(height: 8),
            Text(
              s.otp.isLocked
                  ? 'OTP locked after ${s.otp.failedAttempts} wrong tries. Issue a new one.'
                  : s.otp.isExpired(now)
                  ? 'OTP expired. Issue a new one.'
                  : 'OTP valid until ${formatLocal(s.otp.expiresAt, now.timeZoneOffset.inMinutes)}'
                        ' · ${s.otp.attemptsLeft} tries left',
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () => capture(Outcome.delivered),
              icon: const Icon(Icons.verified_outlined),
              label: const Text('Capture delivery'),
            ),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => capture(Outcome.failed),
              child: const Text('Could not deliver'),
            ),
            TextButton(
              onPressed: () async {
                final code = await StoreScope.read(context).reissueOtp(s.id);
                if (code != null && context.mounted) {
                  await showOtpDialog(
                    context,
                    store.archive.shipmentById(s.id)!,
                    code,
                  );
                }
              },
              child: const Text('Issue a new OTP'),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            records.isEmpty ? 'No attempts yet' : 'Attempts',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          for (final r in records) RecordCard(shipment: s, record: r),
        ],
      ),
    );
  }
}

class _Facts extends StatelessWidget {
  const _Facts(this.rows);

  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (k, v) in rows)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 130,
                  child: Text(k, style: TextStyle(color: muted)),
                ),
                Expanded(child: SelectableText(v)),
              ],
            ),
          ),
      ],
    );
  }
}

/// A sealed attempt: its evidence, its weaknesses, and the button that hands
/// the POD to the mail app.
class RecordCard extends StatelessWidget {
  const RecordCard({required this.shipment, required this.record, super.key});

  final Shipment shipment;
  final DeliveryRecord record;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final r = record;
    final delivered = r.outcome == Outcome.delivered;
    final weak = store.weaknessesOf(r);
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              delivered
                  ? 'Delivered'
                  : 'Not delivered — ${r.failReason?.label}',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: delivered ? AppTheme.okInk : AppTheme.warnInk,
              ),
            ),
            const SizedBox(height: 8),
            _Facts([
              ('Time', r.localTime),
              ('Location', r.fix?.describe() ?? 'None'),
              if (delivered)
                ('OTP', r.otpVerified ? 'Verified' : 'Not verified'),
              if (delivered)
                ('Received by', '${r.receivedBy} (${r.relation?.label})'),
              if (delivered) ('Condition', r.condition?.label ?? ''),
              if (r.remarks.isNotEmpty) ('Remarks', r.remarks),
              ('Record', '#${r.seq} · ${r.hash.substring(0, 16)}…'),
            ]),
            for (final w in weak)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  '⚠ $w',
                  style: const TextStyle(color: AppTheme.warnInk),
                ),
              ),
            if (r.photos.isNotEmpty) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [for (final p in r.photos) _Thumb(p.fileName)],
              ),
            ],
            if (r.signature != null) ...[
              const SizedBox(height: 8),
              Container(
                height: 100,
                color: Colors.white,
                child: CustomPaint(painter: SignaturePainter(r.signature!)),
              ),
            ],
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                final pkg = await store.podPackage(r);
                if (!context.mounted) return;
                await StoreScope.deviceOf(context).share(
                  subject: pkg.subject,
                  text: 'To: ${shipment.shipperEmail}\n\n${pkg.body}',
                  filePaths: pkg.files,
                );
              },
              icon: const Icon(Icons.forward_to_inbox_outlined),
              label: const Text('Email POD to shipper'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb(this.fileName);

  final String fileName;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: StoreScope.read(context).readPhoto(fileName),
      builder: (context, snap) {
        final bytes = snap.data;
        return ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: 96,
            height: 96,
            child: bytes == null
                ? const ColoredBox(color: Colors.black12)
                : Image.memory(
                    bytes,
                    fit: BoxFit.cover,
                    semanticLabel: 'Delivery photo',
                    errorBuilder: (_, _, _) =>
                        const ColoredBox(color: Colors.black12),
                  ),
          ),
        );
      },
    );
  }
}

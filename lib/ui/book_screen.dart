import 'package:flutter/material.dart';

import '../domain/money.dart';
import '../domain/otp.dart';
import '../domain/shipment.dart';
import 'app_scope.dart';
import 'shipment_screen.dart';

/// Books a consignment and issues its OTP.
class BookScreen extends StatefulWidget {
  const BookScreen({super.key});

  @override
  State<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends State<BookScreen> {
  final _draft = ShipmentDraft();
  bool _tried = false;
  bool _busy = false;

  Future<void> _book() async {
    final store = StoreScope.read(context);
    setState(() => _tried = true);
    if (_draft.validate(takenReferences: store.archive.references).isNotEmpty) {
      return;
    }
    setState(() => _busy = true);
    final booked = await store.book(_draft);
    if (!mounted || booked == null) return;
    final (shipment, code) = booked;
    await showOtpDialog(context, shipment, code);
    if (!mounted) return;
    await Navigator.pushReplacement(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ShipmentScreen(shipmentId: shipment.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final errors = _tried
        ? _draft.validate(takenReferences: store.archive.references)
        : const <String, String>{};

    Widget field(
      String key,
      String label,
      String initial,
      void Function(String) set, {
      TextInputType? type,
      int lines = 1,
      String? help,
    }) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextFormField(
        key: ValueKey(key),
        initialValue: initial,
        keyboardType: type,
        maxLines: lines,
        decoration: InputDecoration(
          labelText: label,
          errorText: errors[key],
          helperText: help,
        ),
        onChanged: (v) => setState(() => set(v)),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Book a consignment')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          field(
            'reference',
            'Tracking / AWB no.',
            _draft.reference,
            (v) => _draft.reference = v,
          ),
          field(
            'shipperName',
            'Shipper',
            _draft.shipperName,
            (v) => _draft.shipperName = v,
          ),
          field(
            'shipperEmail',
            'Shipper email (the POD goes here)',
            _draft.shipperEmail,
            (v) => _draft.shipperEmail = v,
            type: TextInputType.emailAddress,
          ),
          field(
            'consigneeName',
            'Consignee',
            _draft.consigneeName,
            (v) => _draft.consigneeName = v,
          ),
          field(
            'consigneePhone',
            'Consignee phone (optional)',
            _draft.consigneePhone,
            (v) => _draft.consigneePhone = v,
            type: TextInputType.phone,
          ),
          field(
            'address',
            'Delivery address',
            _draft.address,
            (v) => _draft.address = v,
            lines: 3,
          ),
          field(
            'contents',
            'Contents (optional)',
            _draft.contents,
            (v) => _draft.contents = v,
          ),
          field(
            'packages',
            'Packages',
            _draft.packages,
            (v) => _draft.packages = v,
            type: TextInputType.number,
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: field(
                  'value',
                  'Declared value (optional)',
                  _draft.value,
                  (v) => _draft.value = v,
                  type: const TextInputType.numberWithOptions(decimal: true),
                ),
              ),
              const SizedBox(width: 12),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SegmentedButton<Currency>(
                  segments: [
                    for (final c in Currency.values)
                      ButtonSegment(value: c, label: Text(c.code)),
                  ],
                  selected: {_draft.currency},
                  onSelectionChanged: (v) =>
                      setState(() => _draft.currency = v.first),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Goods travel against',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          SegmentedButton<DocKind>(
            segments: const [
              ButtonSegment(value: DocKind.inGst, label: Text('India GST')),
              ButtonSegment(value: DocKind.phBir, label: Text('PH BIR')),
              ButtonSegment(value: DocKind.none, label: Text('Neither')),
            ],
            selected: {_draft.docKind},
            onSelectionChanged: (v) => setState(() {
              _draft.docKind = v.first;
              if (v.first == DocKind.phBir) _draft.currency = Currency.php;
              if (v.first == DocKind.inGst) _draft.currency = Currency.inr;
            }),
          ),
          const SizedBox(height: 12),
          field(
            'docNumber',
            _draft.docKind.referenceLabel,
            _draft.docNumber,
            (v) => _draft.docNumber = v,
          ),
          if (_draft.docKind != DocKind.none)
            field(
              'taxId',
              '${_draft.docKind.taxIdLabel} (optional)',
              _draft.taxId,
              (v) => _draft.taxId = v,
              help: _draft.docKind == DocKind.inGst
                  ? 'Checked for shape and check digit'
                  : 'Checked for shape only',
            ),
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _busy ? null : _book,
            child: const Text('Book and issue OTP'),
          ),
        ],
      ),
    );
  }
}

/// Shows a freshly issued code once and offers to send it to the recipient.
Future<void> showOtpDialog(BuildContext context, Shipment s, String code) {
  final device = StoreScope.deviceOf(context);
  final message =
      'Your delivery code for consignment ${s.reference} from ${s.shipperName} '
      'is $code. Give it to the delivery person only when you have the '
      'parcel in hand.';
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      title: const Text('Recipient OTP'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SelectableText(
            '${code.substring(0, 3)} ${code.substring(3)}',
            style: Theme.of(
              ctx,
            ).textTheme.headlineMedium?.copyWith(letterSpacing: 4),
          ),
          const SizedBox(height: 12),
          Text(
            'Shown once. The app keeps only a hash of it. Send it to '
            '${s.consigneeName} now; they read it out at the door. Valid '
            '${OtpLock.defaultValidity.inDays} days, ${OtpLock.maxAttempts} '
            'wrong tries.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => device.share(
            subject: 'Delivery code ${s.reference}',
            text: message,
          ),
          child: const Text('Send to recipient'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Done'),
        ),
      ],
    ),
  );
}

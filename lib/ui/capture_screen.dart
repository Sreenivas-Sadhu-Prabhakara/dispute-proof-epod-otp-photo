import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/device.dart';
import '../domain/delivery.dart';
import '../domain/otp.dart';
import '../domain/signature.dart';
import 'app_scope.dart';
import 'signature_pad.dart';
import 'theme.dart';

/// The doorstep: OTP, photos, signature, GPS and time, then seal.
class CaptureScreen extends StatefulWidget {
  const CaptureScreen({
    required this.shipmentId,
    required this.outcome,
    super.key,
  });

  final String shipmentId;
  final Outcome outcome;

  @override
  State<CaptureScreen> createState() => _CaptureScreenState();
}

class _CaptureScreenState extends State<CaptureScreen> {
  late final DeliveryDraft _d = DeliveryDraft(outcome: widget.outcome);
  final Map<String, Uint8List> _thumbs = {};
  final _otp = TextEditingController();
  OtpLock? _verifiedLock;
  String? _otpMessage;
  bool _noOtp = false;
  String? _gpsProblem;
  bool _locating = false;
  bool _sealing = false;

  bool get _delivering => widget.outcome == Outcome.delivered;

  @override
  void initState() {
    super.initState();
    // Start the GPS at once: a fix takes seconds, the signature takes longer.
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  @override
  void dispose() {
    _otp.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() => _locating = true);
    final LocationResult res = await StoreScope.deviceOf(context).locate();
    if (!mounted) return;
    setState(() {
      _locating = false;
      _d.fix = res.fix;
      _gpsProblem = res.problem;
    });
  }

  Future<void> _checkOtp() async {
    final store = StoreScope.read(context);
    final res = await store.checkOtp(widget.shipmentId, _otp.text);
    if (!mounted) return;
    setState(() {
      switch (res.outcome) {
        case OtpOutcome.verified:
          _verifiedLock = res.lock;
          _d.otpVerified = true;
          _otpMessage = 'OTP verified.';
        case OtpOutcome.wrong:
          _otpMessage = res.attemptsLeft == 0
              ? 'Wrong code. The OTP is now locked.'
              : 'Wrong code. ${res.attemptsLeft} tries left.';
        case OtpOutcome.malformed:
          _otpMessage = 'Type the $otpLength digits the recipient reads out.';
        case OtpOutcome.locked:
          _otpMessage =
              'Locked after too many wrong codes. Record why below, or ask the dispatcher for a new OTP.';
        case OtpOutcome.expired:
          _otpMessage =
              'This OTP has expired. Record why below, or ask the dispatcher for a new one.';
        case OtpOutcome.alreadyUsed:
          _otpMessage = 'This OTP was already used.';
      }
    });
  }

  Future<void> _photo() async {
    final store = StoreScope.read(context);
    final bytes = await StoreScope.deviceOf(context).takePhoto();
    if (bytes == null) return;
    final ev = await store.addPhoto(bytes);
    if (!mounted) return;
    if (ev == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('This phone would not store the photo.')),
      );
      return;
    }
    setState(() {
      _d.photos.add(ev);
      _thumbs[ev.fileName] = bytes;
    });
  }

  Future<void> _seal() async {
    setState(() => _sealing = true);
    final store = StoreScope.read(context);
    final r = await store.seal(
      widget.shipmentId,
      _d,
      verifiedLock: _verifiedLock,
    );
    if (!mounted) return;
    Navigator.pop(context);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Record #${r.seq} sealed. Email the POD from the attempt card.',
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> children) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 8),
        ...children,
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final s = store.archive.shipmentById(widget.shipmentId)!;
    final missing = _d.missing();
    final weak = missing.isEmpty
        ? _d.weaknesses(DateTime.now())
        : const <String>[];

    return Scaffold(
      appBar: AppBar(
        title: Text(_delivering ? 'Deliver ${s.reference}' : 'Failed attempt'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
        children: [
          Text('${s.consigneeName} · ${s.address}'),
          if (_delivering)
            _section('1. Recipient\'s OTP', [
              if (_d.otpVerified)
                const Text(
                  '✓ OTP verified',
                  style: TextStyle(
                    color: AppTheme.okInk,
                    fontWeight: FontWeight.w700,
                  ),
                )
              else if (!_noOtp) ...[
                TextField(
                  controller: _otp,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: 'Code the recipient reads out',
                    helperText: _otpMessage,
                  ),
                ),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: _checkOtp,
                  child: const Text('Check OTP'),
                ),
              ],
              if (!_d.otpVerified)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Recipient cannot give the OTP'),
                  value: _noOtp,
                  onChanged: (v) => setState(() {
                    _noOtp = v;
                    if (!v) _d.otpWaiver = '';
                  }),
                ),
              if (_noOtp && !_d.otpVerified)
                TextField(
                  decoration: const InputDecoration(
                    labelText: 'Why not? (printed on the POD)',
                  ),
                  onChanged: (v) => setState(() => _d.otpWaiver = v),
                ),
            ]),
          _section(
            _delivering
                ? '2. Photo of the delivered goods'
                : 'Photo (optional)',
            [
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in _d.photos)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.memory(
                        _thumbs[p.fileName]!,
                        width: 88,
                        height: 88,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const SizedBox(
                          width: 88,
                          height: 88,
                          child: ColoredBox(color: Colors.black12),
                        ),
                      ),
                    ),
                ],
              ),
              if (_d.photos.length < DeliveryDraft.maxPhotos)
                OutlinedButton.icon(
                  onPressed: _photo,
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(
                    _d.photos.isEmpty ? 'Take photo' : 'Take another',
                  ),
                ),
            ],
          ),
          if (_delivering) ...[
            _section('3. Who received it', [
              TextField(
                decoration: const InputDecoration(
                  labelText: 'Name of the person receiving',
                ),
                onChanged: (v) => setState(() => _d.receivedBy = v),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final rel in Relation.values)
                    ChoiceChip(
                      label: Text(rel.label),
                      selected: _d.relation == rel,
                      onSelected: (_) => setState(() => _d.relation = rel),
                    ),
                ],
              ),
            ]),
            _section('4. Condition', [
              Wrap(
                spacing: 8,
                children: [
                  for (final c in Condition.values)
                    ChoiceChip(
                      label: Text(c.label),
                      selected: _d.condition == c,
                      onSelected: (_) => setState(() => _d.condition = c),
                    ),
                ],
              ),
            ]),
          ] else
            _section('Why it could not be delivered', [
              Wrap(
                spacing: 8,
                children: [
                  for (final f in FailReason.values)
                    ChoiceChip(
                      label: Text(f.label),
                      selected: _d.failReason == f,
                      onSelected: (_) => setState(() => _d.failReason = f),
                    ),
                ],
              ),
            ]),
          const SizedBox(height: 8),
          TextField(
            decoration: const InputDecoration(labelText: 'Remarks'),
            maxLines: 2,
            onChanged: (v) => setState(() => _d.remarks = v),
          ),
          if (_delivering)
            _section('5. Recipient\'s signature', [
              SignaturePad(
                value: _d.signature,
                onChanged: (sig) => setState(() => _d.signature = sig),
              ),
              TextButton(
                onPressed: () => setState(() => _d.signature = Signature.empty),
                child: const Text('Clear signature'),
              ),
            ]),
          _section('Location and time', [
            if (_locating)
              const Text('Getting a GPS fix…')
            else if (_d.fix != null)
              Text(
                '${_d.fix!.describe()}${_d.fix!.mocked ? ' — mock location reported' : ''}',
              )
            else ...[
              Text(_gpsProblem ?? 'No fix yet.'),
              TextField(
                decoration: const InputDecoration(
                  labelText: 'If there is no fix, say why',
                ),
                onChanged: (v) => setState(() => _d.noFixReason = v),
              ),
            ],
            TextButton(
              onPressed: _locating ? null : _locate,
              child: const Text('Read GPS again'),
            ),
            const Text('Time is taken from the phone clock when you seal.'),
          ]),
          const SizedBox(height: 20),
          for (final m in missing)
            Text(
              '• $m',
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          for (final w in weak)
            Text('⚠ $w', style: const TextStyle(color: AppTheme.warnInk)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: missing.isEmpty && !_sealing ? _seal : null,
            child: const Text('Seal the record'),
          ),
          const SizedBox(height: 8),
          const Text('Once sealed, a record cannot be edited — only added to.'),
        ],
      ),
    );
  }
}

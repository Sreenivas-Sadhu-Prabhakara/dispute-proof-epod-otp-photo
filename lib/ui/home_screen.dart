import 'package:flutter/material.dart';

import '../domain/archive.dart';
import '../domain/delivery.dart';
import '../domain/shipment.dart';
import 'app_scope.dart';
import 'book_screen.dart';
import 'shipment_screen.dart';
import 'theme.dart';

/// The archive: every consignment, searchable, newest first.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _search = TextEditingController();
  ShipmentStatus? _status;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final store = StoreScope.read(context);
    final problems = await store.verifyArchive();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          problems.isEmpty ? 'Archive intact' : 'Archive has problems',
        ),
        content: SingleChildScrollView(
          child: Text(
            problems.isEmpty
                ? 'All ${store.archive.records.length} records still match '
                      'what was sealed, every link in the chain holds, and '
                      'every photo on this phone matches its hash.'
                : problems.join('\n\n'),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportCsv() async {
    final store = StoreScope.read(context);
    final device = StoreScope.deviceOf(context);
    final path = await store.exportCsv();
    await device.share(
      subject: 'ePOD archive export',
      text: 'ePOD archive: ${store.archive.shipments.length} consignments.',
      filePaths: [?path],
    );
  }

  Future<void> _deleteAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete the whole archive?'),
        content: const Text(
          'Every consignment, delivery record and photo on this phone will be '
          'erased. There is no copy anywhere else. Export first if you need it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete everything'),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      await StoreScope.read(context).deleteEverything();
    }
  }

  void _about() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('What this app does not do'),
        content: const SingleChildScrollView(
          child: Text(
            'No account, no server, no sync. The archive lives on this phone '
            'only; export it to keep a copy.\n\n'
            'It never sends anything itself: OTPs and POD emails go out from '
            'your own SMS, WhatsApp or mail app, through the share sheet.\n\n'
            'The OTP is checked on this phone against a stored hash. Someone '
            'with full access to the phone and its files could defeat it; it '
            'stops a driver guessing at the door, not a determined insider.\n\n'
            'The time is the phone\'s clock and the location is the phone\'s '
            'GPS. The record notes a mock location when the phone reports one, '
            'but cannot prove the clock was right.\n\n'
            'A drawn signature is an electronic record of acceptance. It is '
            'not an Aadhaar eSign or a digital signature certificate.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final results = store.archive.search(
      ArchiveQuery(text: _search.text, status: _status),
    );
    final notes = [
      ?store.loadNote,
      ?store.saveError,
      if (!store.isPersistent)
        'This phone gave the app no storage: nothing will be kept after it closes.',
    ];

    return Scaffold(
      appBar: AppBar(
        title: const Text('ePOD'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'More',
            onSelected: (v) => switch (v) {
              'verify' => _verify(),
              'csv' => _exportCsv(),
              'delete' => _deleteAll(),
              _ => _about(),
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'verify', child: Text('Verify archive')),
              PopupMenuItem(value: 'csv', child: Text('Export archive (CSV)')),
              PopupMenuItem(
                value: 'about',
                child: Text('What this app does not do'),
              ),
              PopupMenuItem(value: 'delete', child: Text('Delete everything')),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const BookScreen()),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Book a consignment'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          for (final n in notes)
            Card(
              color: scheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  n,
                  style: TextStyle(color: scheme.onErrorContainer),
                ),
              ),
            ),
          TextField(
            controller: _search,
            decoration: const InputDecoration(
              labelText: 'Search tracking no., name, address, invoice',
              prefixIcon: Icon(Icons.search),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              for (final (label, value) in [
                ('All', null),
                ('Pending', ShipmentStatus.pending),
                ('Attempted', ShipmentStatus.attempted),
                ('Delivered', ShipmentStatus.delivered),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: _status == value,
                  onSelected: (_) => setState(() => _status = value),
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (store.archive.shipments.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Text(
                'No consignments yet.\nBook one, send the recipient their OTP, '
                'and capture the delivery at the door.',
                textAlign: TextAlign.center,
              ),
            )
          else if (results.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 32),
              child: Text('Nothing matches.', textAlign: TextAlign.center),
            ),
          for (final s in results) _ShipmentTile(s),
        ],
      ),
    );
  }
}

class _ShipmentTile extends StatelessWidget {
  const _ShipmentTile(this.s);

  final Shipment s;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final pod = store.archive.deliveryOf(s.id);
    final scheme = Theme.of(context).colorScheme;
    final (label, color) = switch (s.status) {
      ShipmentStatus.delivered => ('Delivered', AppTheme.okInk),
      ShipmentStatus.attempted => ('Attempted', AppTheme.warnInk),
      ShipmentStatus.pending => ('Pending', scheme.onSurfaceVariant),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(s.reference),
      subtitle: Text(
        pod == null
            ? '${s.consigneeName} · ${s.address}'
            : '${s.consigneeName} · ${pod.localTime}'
                  '${pod.outcome == Outcome.delivered && !pod.otpVerified ? ' · no OTP' : ''}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: Text(
        label,
        style: TextStyle(color: color, fontWeight: FontWeight.w700),
      ),
      onTap: () => Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => ShipmentScreen(shipmentId: s.id),
        ),
      ),
    );
  }
}

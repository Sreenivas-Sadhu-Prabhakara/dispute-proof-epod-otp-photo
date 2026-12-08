import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'data/archive_repository.dart';
import 'data/device.dart';
import 'data/epod_store.dart';
import 'ui/app_scope.dart';
import 'ui/home_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // If the phone will not give the app its own storage, the app still runs
  // and says that nothing will be kept, rather than refusing to start.
  ArchiveRepository repository;
  try {
    final docs = await getApplicationDocumentsDirectory();
    repository = FileArchiveRepository(Directory('${docs.path}/epod'));
  } on Exception {
    repository = MemoryArchiveRepository();
  }

  runApp(EpodApp(store: EpodStore(repository), device: PlatformDevice()));
}

class EpodApp extends StatefulWidget {
  const EpodApp({required this.store, required this.device, super.key});

  final EpodStore store;
  final DeviceCapture device;

  @override
  State<EpodApp> createState() => _EpodAppState();
}

class _EpodAppState extends State<EpodApp> {
  @override
  void dispose() {
    widget.store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StoreScope(
      notifier: widget.store,
      device: widget.device,
      child: MaterialApp(
        title: 'ePOD',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        home: const HomeScreen(),
      ),
    );
  }
}

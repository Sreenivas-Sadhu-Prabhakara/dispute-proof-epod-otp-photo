import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// `lib/domain/` holds every rule and must run without a device, so this
/// test fails the build if Flutter or a platform plugin creeps into it.
void main() {
  final domain = Directory('lib/domain');

  test('no file in lib/domain imports Flutter or a platform plugin', () {
    const banned = <String>[
      'package:flutter/',
      'dart:ui',
      'dart:io',
      'package:image_picker/',
      'package:geolocator/',
      'package:path_provider/',
      'package:share_plus/',
    ];
    final offences = <String>[];
    for (final file in domain.listSync().whereType<File>()) {
      for (final line in file.readAsLinesSync()) {
        final t = line.trim();
        if (!t.startsWith('import ') && !t.startsWith('export ')) continue;
        offences.addAll([
          for (final b in banned)
            if (t.contains(b)) '${file.path}: $t',
        ]);
      }
    }
    expect(offences, isEmpty);
  });

  test('nothing in lib makes a network call', () {
    const banned = <String>[
      'package:http/',
      'dart:html',
      'HttpClient',
      'Socket.connect',
      'WebSocket',
    ];
    final offences = <String>[];
    for (final e in Directory('lib').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final src = e.readAsStringSync();
      offences.addAll([
        for (final b in banned)
          if (src.contains(b)) '${e.path}: $b',
      ]);
    }
    expect(offences, isEmpty);
  });

  test('the released Android app asks for no INTERNET permission', () {
    final manifest = File(
      'android/app/src/main/AndroidManifest.xml',
    ).readAsStringSync();
    expect(manifest, isNot(contains('android.permission.INTERNET')));
  });
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:epod/data/archive_repository.dart';
import 'package:epod/data/device.dart';
import 'package:epod/data/epod_store.dart';
import 'package:epod/domain/geo.dart';
import 'package:epod/domain/shipment.dart';
import 'package:epod/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Camera, GPS and share sheet, scripted.
class FakeDevice implements DeviceCapture {
  final List<({String subject, String text, List<String> files})> shared = [];
  LocationResult location = LocationResult.fix(
    GeoFix(latE6: 14599500, lonE6: 120984200, accuracyM: 6, at: DateTime.now()),
  );

  // A 1x1 transparent PNG.
  static final Uint8List png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
  );

  @override
  Future<Uint8List?> takePhoto() async => png;

  @override
  Future<LocationResult> locate() async => location;

  @override
  Future<void> share({
    required String subject,
    required String text,
    List<String> filePaths = const [],
  }) async => shared.add((subject: subject, text: text, files: filePaths));
}

Future<(EpodStore, FakeDevice)> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(480, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final store = EpodStore(MemoryArchiveRepository());
  final device = FakeDevice();
  await tester.pumpWidget(EpodApp(store: store, device: device));
  await tester.pumpAndSettle();
  return (store, device);
}

Future<void> tapText(WidgetTester tester, String text) async {
  final f = find.text(text);
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// Books one consignment through the form and returns the OTP shown.
Future<String> bookOne(WidgetTester tester) async {
  await tapText(tester, 'Book a consignment');
  Future<void> type(String key, String v) =>
      tester.enterText(find.byKey(ValueKey(key)), v);
  await type('reference', 'lbc-778');
  await type('shipperName', 'Bayani Supplies');
  await type('shipperEmail', 'ops@example.com');
  await type('consigneeName', 'Maria Santos');
  await type('address', '45 Rizal St, Quezon City');
  await tester.pumpAndSettle();
  await tapText(tester, 'PH BIR');
  await tapText(tester, 'Book and issue OTP');

  expect(find.text('Recipient OTP'), findsOneWidget);
  final shown = tester
      .widget<SelectableText>(find.byType(SelectableText).first)
      .data!;
  return shown.replaceAll(' ', '');
}

void main() {
  testWidgets('an empty archive invites the first booking', (tester) async {
    await pumpApp(tester);
    expect(find.text('ePOD'), findsOneWidget);
    expect(find.textContaining('No consignments yet'), findsOneWidget);
    expect(find.textContaining('nothing will be kept'), findsOneWidget);
  });

  testWidgets('the booking form refuses an incomplete consignment', (
    tester,
  ) async {
    final (store, _) = await pumpApp(tester);
    await tapText(tester, 'Book a consignment');
    await tapText(tester, 'Book and issue OTP');
    expect(
      find.text('Give the consignment a tracking number.'),
      findsOneWidget,
    );
    expect(find.text('Who should receive it?'), findsOneWidget);
    expect(store.archive.shipments, isEmpty);
  });

  testWidgets('book, verify OTP, photo, sign, seal, email the POD', (
    tester,
  ) async {
    final (store, device) = await pumpApp(tester);
    final code = await bookOne(tester);
    expect(code, matches(RegExp(r'^\d{6}$')));

    await tapText(tester, 'Send to recipient');
    expect(device.shared.single.text, contains(code));
    expect(device.shared.single.text, contains('LBC-778'));
    await tapText(tester, 'Done');

    // On the consignment page.
    expect(find.text('LBC-778'), findsOneWidget);
    expect(store.archive.shipments.single.docKind, DocKind.phBir);
    await tapText(tester, 'Capture delivery');

    final seal = find.widgetWithText(FilledButton, 'Seal the record');
    expect(tester.widget<FilledButton>(seal).onPressed, isNull);
    expect(find.textContaining('Take at least one photo'), findsOneWidget);
    expect(find.textContaining('14.599500, 120.984200'), findsOneWidget);

    // A wrong code first, then the right one.
    final wrong = code == '000000' ? '111111' : '000000';
    await tester.enterText(find.byType(TextField).first, wrong);
    await tapText(tester, 'Check OTP');
    expect(find.text('Wrong code. 4 tries left.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, code);
    await tapText(tester, 'Check OTP');
    expect(find.text('✓ OTP verified'), findsOneWidget);

    await tapText(tester, 'Take photo');
    await tester.enterText(
      find.widgetWithText(TextField, 'Name of the person receiving'),
      'Maria Santos',
    );
    await tester.pumpAndSettle();

    final pad = find.bySemanticsLabel(RegExp('Signature box'));
    await tester.ensureVisible(pad);
    await tester.timedDrag(
      pad,
      const Offset(220, 40),
      const Duration(milliseconds: 400),
    );
    await tester.pumpAndSettle();

    expect(tester.widget<FilledButton>(seal).onPressed, isNotNull);
    await tester.ensureVisible(seal);
    await tester.tap(seal);
    await tester.pumpAndSettle();

    final r = store.archive.records.single;
    expect(r.otpVerified, isTrue);
    expect(r.photos, hasLength(1));
    expect(r.signature!.isPlausible, isTrue);
    expect(r.fix!.latE6, 14599500);
    expect(store.archive.shipments.single.status, ShipmentStatus.delivered);
    expect(find.text('Delivered'), findsOneWidget);
    expect(find.text('Capture delivery'), findsNothing);

    await tapText(tester, 'Email POD to shipper');
    final mail = device.shared.last;
    expect(mail.subject, startsWith('POD LBC-778: Delivered'));
    expect(mail.text, contains('To: ops@example.com'));
    expect(mail.text, contains('verified at the door'));

    // Back in the archive, it is findable and marked delivered.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'santos');
    await tester.pumpAndSettle();
    expect(find.text('LBC-778'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Delivered'), findsOneWidget);
  });

  testWidgets('no GPS fix needs a reason before a failed attempt seals', (
    tester,
  ) async {
    final (store, device) = await pumpApp(tester);
    device.location = const LocationResult.problem(
      'Location permission was refused.',
    );
    await bookOne(tester);
    await tapText(tester, 'Done');
    await tapText(tester, 'Could not deliver');

    expect(find.text('Location permission was refused.'), findsOneWidget);
    await tapText(tester, 'Premises closed');
    final seal = find.widgetWithText(FilledButton, 'Seal the record');
    expect(tester.widget<FilledButton>(seal).onPressed, isNull);

    await tester.enterText(
      find.widgetWithText(TextField, 'If there is no fix, say why'),
      'Permission refused on this phone',
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('No GPS location'), findsOneWidget);
    await tester.ensureVisible(seal);
    await tester.tap(seal);
    await tester.pumpAndSettle();

    expect(store.archive.shipments.single.status, ShipmentStatus.attempted);
    expect(find.text('Not delivered — Premises closed'), findsOneWidget);
    expect(find.text('Capture delivery'), findsOneWidget, reason: 'can retry');
  });

  testWidgets('verify archive reports an intact chain', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Verify archive');
    expect(find.text('Archive intact'), findsOneWidget);
  });
}

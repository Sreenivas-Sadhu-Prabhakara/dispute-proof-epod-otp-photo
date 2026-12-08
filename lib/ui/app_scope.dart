import 'package:flutter/widgets.dart';

import '../data/device.dart';
import '../data/epod_store.dart';

/// Hands the archive down the widget tree and rebuilds the screens above it
/// when it changes. One [InheritedNotifier] instead of a state package: the
/// app has one piece of shared state.
class StoreScope extends InheritedNotifier<EpodStore> {
  const StoreScope({
    required EpodStore super.notifier,
    required this.device,
    required super.child,
    super.key,
  });

  /// Camera, GPS and share sheet.
  final DeviceCapture device;

  static EpodStore of(BuildContext context) {
    final store = context
        .dependOnInheritedWidgetOfExactType<StoreScope>()
        ?.notifier;
    assert(store != null, 'No StoreScope above this widget');
    return store!;
  }

  /// For callbacks that only need to act, not rebuild.
  static EpodStore read(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.notifier!;

  static DeviceCapture deviceOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.device;
}

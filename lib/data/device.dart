import 'dart:typed_data';

import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../domain/geo.dart';

/// A location reading, or why there is none.
class LocationResult {
  const LocationResult.fix(GeoFix this.fix) : problem = null;
  const LocationResult.problem(String this.problem) : fix = null;

  final GeoFix? fix;
  final String? problem;
}

/// The three things only the phone can do: the camera, the GPS and the share
/// sheet. Behind one interface so the screens can be tested without them.
abstract class DeviceCapture {
  /// A photo from the camera, or null if the driver cancelled.
  Future<Uint8List?> takePhoto();

  Future<LocationResult> locate();

  /// Hands text and files to the phone's share sheet / mail app. The app
  /// never sends anything itself.
  Future<void> share({
    required String subject,
    required String text,
    List<String> filePaths = const [],
  });
}

class PlatformDevice implements DeviceCapture {
  final ImagePicker _picker = ImagePicker();

  @override
  Future<Uint8List?> takePhoto() async {
    // Camera only, never the gallery: a delivery photo must be taken now.
    final shot = await _picker.pickImage(
      source: ImageSource.camera,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 80,
    );
    return shot?.readAsBytes();
  }

  @override
  Future<LocationResult> locate() async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        return const LocationResult.problem(
          'Location is switched off on this phone.',
        );
      }
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied ||
          perm == LocationPermission.deniedForever) {
        return const LocationResult.problem('Location permission was refused.');
      }
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 30),
        ),
      );
      return LocationResult.fix(
        GeoFix.fromDegrees(
          lat: p.latitude,
          lon: p.longitude,
          accuracyM: p.accuracy,
          at: p.timestamp,
          mocked: p.isMocked,
        ),
      );
    } on Exception catch (e) {
      return LocationResult.problem('No GPS fix: ${e.runtimeType}.');
    }
  }

  @override
  Future<void> share({
    required String subject,
    required String text,
    List<String> filePaths = const [],
  }) async {
    await SharePlus.instance.share(
      ShareParams(
        subject: subject,
        text: text,
        files: filePaths.isEmpty ? null : [for (final p in filePaths) XFile(p)],
      ),
    );
  }
}

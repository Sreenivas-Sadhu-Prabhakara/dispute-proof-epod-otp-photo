/// Where the phone was when the parcel changed hands.
///
/// Coordinates are kept as whole micro-degrees (about 11 cm at the equator) so
/// a fix written into a delivery record reads back bit-for-bit identical and
/// its hash never changes because of float formatting.
library;

class GeoFix {
  const GeoFix({
    required this.latE6,
    required this.lonE6,
    required this.accuracyM,
    required this.at,
    this.mocked = false,
  });

  /// From a platform reading in decimal degrees.
  factory GeoFix.fromDegrees({
    required double lat,
    required double lon,
    required double accuracyM,
    required DateTime at,
    bool mocked = false,
  }) => GeoFix(
    latE6: (lat * 1e6).round(),
    lonE6: (lon * 1e6).round(),
    accuracyM: accuracyM.isFinite ? accuracyM.round() : -1,
    at: at.toUtc(),
    mocked: mocked,
  );

  final int latE6;
  final int lonE6;

  /// Radius the platform is ~68% sure the phone is within, metres; -1 if the
  /// platform gave none.
  final int accuracyM;

  /// When the platform took the reading (UTC).
  final DateTime at;

  /// True when the platform reports the location came from a mock provider.
  final bool mocked;

  double get lat => latE6 / 1e6;
  double get lon => lonE6 / 1e6;

  /// A fix with impossible coordinates is treated as no fix at all.
  bool get isValid =>
      latE6.abs() <= 90000000 &&
      lonE6.abs() <= 180000000 &&
      !(latE6 == 0 && lonE6 == 0);

  /// `12.971600, 77.594600`
  String get coordinates => '${_deg(latE6)}, ${_deg(lonE6)}';

  static String _deg(int e6) {
    final neg = e6 < 0;
    final a = e6.abs();
    return '${neg ? '-' : ''}${a ~/ 1000000}.${(a % 1000000).toString().padLeft(6, '0')}';
  }

  /// `12.971600, 77.594600 (±8 m)`
  String describe() =>
      accuracyM < 0 ? coordinates : '$coordinates (±$accuracyM m)';

  /// A link anyone can open to see the spot on a map. Text only: the app
  /// itself never fetches it.
  String get mapLink =>
      'https://www.openstreetmap.org/?mlat=${_deg(latE6)}&mlon=${_deg(lonE6)}#map=18/${_deg(latE6)}/${_deg(lonE6)}';

  String canonical() =>
      'geo:$latE6,$lonE6;acc=$accuracyM;at=${at.toIso8601String()};mock=$mocked';

  Map<String, Object?> toJson() => {
    'latE6': latE6,
    'lonE6': lonE6,
    'acc': accuracyM,
    'at': at.toIso8601String(),
    'mock': mocked,
  };

  static GeoFix fromJson(Map<String, Object?> j) => GeoFix(
    latE6: j['latE6'] as int,
    lonE6: j['lonE6'] as int,
    accuracyM: j['acc'] as int,
    at: DateTime.parse(j['at'] as String),
    mocked: j['mock'] as bool? ?? false,
  );
}

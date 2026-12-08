/// The recipient's signature, drawn with a finger on the driver's phone.
///
/// Kept as the strokes themselves — whole-pixel points in the pad's own
/// coordinates — rather than as a picture, so it can be redrawn at any size,
/// written out as SVG for the proof-of-delivery document, and hashed into the
/// delivery record exactly, with no image encoder in between.
library;

import 'dart:math';

class SigPoint {
  const SigPoint(this.x, this.y);

  final int x;
  final int y;

  @override
  bool operator ==(Object other) =>
      other is SigPoint && other.x == x && other.y == y;

  @override
  int get hashCode => Object.hash(x, y);
}

class Signature {
  const Signature({
    required this.strokes,
    required this.width,
    required this.height,
  });

  static const Signature empty = Signature(strokes: [], width: 0, height: 0);

  /// Each stroke is one finger-down-to-finger-up path.
  final List<List<SigPoint>> strokes;

  /// The size of the pad it was drawn on, in logical pixels.
  final int width;
  final int height;

  bool get isEmpty => strokes.every((s) => s.isEmpty);

  /// Adds a point to the current stroke, or starts a new stroke. Consecutive
  /// duplicate points (a finger resting still) are dropped.
  Signature addPoint(SigPoint p, {required bool newStroke}) {
    final next = [for (final s in strokes) List<SigPoint>.of(s)];
    if (newStroke || next.isEmpty) {
      next.add([p]);
    } else if (next.last.isEmpty || next.last.last != p) {
      next.last.add(p);
    }
    return Signature(strokes: next, width: width, height: height);
  }

  Signature resized(int w, int h) =>
      Signature(strokes: strokes, width: w, height: h);

  /// Total length of ink laid down, in pixels.
  double get inkLength {
    var total = 0.0;
    for (final s in strokes) {
      for (var i = 1; i < s.length; i++) {
        final dx = s[i].x - s[i - 1].x;
        final dy = s[i].y - s[i - 1].y;
        total += sqrt(dx * dx + dy * dy);
      }
    }
    return total;
  }

  /// Width and height of the box around all the ink.
  (int, int) get inkBox {
    final pts = [for (final s in strokes) ...s];
    if (pts.isEmpty) return (0, 0);
    final xs = pts.map((p) => p.x);
    final ys = pts.map((p) => p.y);
    return (xs.reduce(max) - xs.reduce(min), ys.reduce(max) - ys.reduce(min));
  }

  /// Ink that could be a signature rather than a stray tap or a dot.
  ///
  /// The bar is deliberately low — anyone's mark counts, including a thumb
  /// squiggle — but a single tap or a short accidental swipe does not.
  bool get isPlausible {
    if (isEmpty) return false;
    final (w, h) = inkBox;
    return inkLength >= minInkLength && max(w, h) >= minInkSpan;
  }

  static const double minInkLength = 60;
  static const int minInkSpan = 40;

  /// A stable text form used for hashing: every point, in order.
  String canonical() {
    final b = StringBuffer('sig:${width}x$height');
    for (final s in strokes) {
      if (s.isEmpty) continue;
      b.write('|');
      b.write(s.map((p) => '${p.x},${p.y}').join(' '));
    }
    return b.toString();
  }

  /// A standalone SVG of the strokes, black ink on transparent.
  String toSvg() {
    final paths = StringBuffer();
    for (final s in strokes) {
      if (s.isEmpty) continue;
      final d = StringBuffer('M${s.first.x} ${s.first.y}');
      if (s.length == 1) d.write(' l0.1 0');
      for (final p in s.skip(1)) {
        d.write(' L${p.x} ${p.y}');
      }
      paths.write('<path d="$d"/>');
    }
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 $width $height" '
        'width="$width" height="$height"><g fill="none" stroke="#111" '
        'stroke-width="2.5" stroke-linecap="round" stroke-linejoin="round">'
        '$paths</g></svg>';
  }

  Map<String, Object?> toJson() => {
    'w': width,
    'h': height,
    's': [
      for (final s in strokes)
        [
          for (final p in s) ...[p.x, p.y],
        ],
    ],
  };

  static Signature fromJson(Map<String, Object?> j) {
    final strokes = <List<SigPoint>>[];
    for (final raw in (j['s'] as List<Object?>)) {
      final flat = (raw as List<Object?>).cast<int>();
      strokes.add([
        for (var i = 0; i + 1 < flat.length; i += 2)
          SigPoint(flat[i], flat[i + 1]),
      ]);
    }
    return Signature(
      strokes: strokes,
      width: j['w'] as int,
      height: j['h'] as int,
    );
  }
}

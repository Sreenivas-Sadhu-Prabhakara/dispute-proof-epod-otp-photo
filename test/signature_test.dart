import 'package:epod/domain/signature.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fixtures.dart';

void main() {
  test('an empty pad and a single tap are not signatures', () {
    expect(Signature.empty.isPlausible, isFalse);
    final tap = const Signature(
      strokes: [],
      width: 300,
      height: 200,
    ).addPoint(const SigPoint(50, 50), newStroke: true);
    expect(tap.isEmpty, isFalse);
    expect(tap.isPlausible, isFalse);
  });

  test('a short accidental swipe is not a signature', () {
    var s = const Signature(
      strokes: [],
      width: 300,
      height: 200,
    ).addPoint(const SigPoint(10, 10), newStroke: true);
    s = s.addPoint(const SigPoint(30, 10), newStroke: false);
    expect(s.inkLength, 20);
    expect(s.isPlausible, isFalse);
  });

  test('a scribble across the pad is a signature', () {
    final s = scribble();
    expect(s.isPlausible, isTrue);
    expect(s.inkLength, greaterThan(Signature.minInkLength));
  });

  test('a finger resting still adds no duplicate points', () {
    var s = const Signature(
      strokes: [],
      width: 10,
      height: 10,
    ).addPoint(const SigPoint(1, 1), newStroke: true);
    s = s.addPoint(const SigPoint(1, 1), newStroke: false);
    expect(s.strokes.single, hasLength(1));
  });

  test('canonical form and SVG carry every stroke', () {
    final s = scribble().addPoint(const SigPoint(5, 5), newStroke: true);
    expect(s.strokes, hasLength(2));
    expect(s.canonical(), startsWith('sig:300x200|10,100 '));
    expect(s.canonical().split('|'), hasLength(3));
    final svg = s.toSvg();
    expect(svg, contains('viewBox="0 0 300 200"'));
    expect('<path'.allMatches(svg), hasLength(2));
  });

  test('JSON round trip keeps the strokes exactly', () {
    final s = scribble();
    final back = Signature.fromJson(s.toJson());
    expect(back.canonical(), s.canonical());
  });
}

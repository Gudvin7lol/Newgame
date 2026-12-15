import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/renderer3d/floor_grout_geometry.dart';

void main() {
  test('floor grout keeps configured real width in millimetres', () {
    final quads = buildFloorTileGroutQuads(
      polygonMm: const [
        math.Point(0, 0),
        math.Point(1200, 0),
        math.Point(1200, 1200),
        math.Point(0, 1200),
      ],
      anchorXMm: 0,
      anchorYMm: 0,
      directionDeg: 0,
      tileWidthMm: 600,
      tileHeightMm: 600,
      offsetXMm: 0,
      offsetYMm: 0,
      groutMm: 4,
    );

    expect(quads, isNotEmpty);
    final quad = quads.first;
    final a = quad.pointsMm[0];
    final b = quad.pointsMm[1];
    final d = quad.pointsMm[3];
    final sideAb = math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));
    final sideAd = math.sqrt(math.pow(a.x - d.x, 2) + math.pow(a.y - d.y, 2));
    expect(math.min(sideAb, sideAd), closeTo(4, 0.0001));
  });

  test('half pattern staggers vertical joints by half a tile', () {
    final quads = buildFloorTileGroutQuads(
      polygonMm: const [
        math.Point(0, 0),
        math.Point(1800, 0),
        math.Point(1800, 1200),
        math.Point(0, 1200),
      ],
      anchorXMm: 0,
      anchorYMm: 0,
      directionDeg: 0,
      tileWidthMm: 600,
      tileHeightMm: 600,
      offsetXMm: 0,
      offsetYMm: 0,
      groutMm: 2,
      pattern: 'half',
    );

    final centers = quads
        .where((q) => (q.pointsMm[0].x - q.pointsMm[1].x).abs() > 0.1)
        .map((q) => (q.pointsMm[0].x + q.pointsMm[1].x) / 2)
        .toSet();
    expect(centers.any((x) => (x - 300).abs() < 0.01), isTrue);
    expect(centers.any((x) => (x - 600).abs() < 0.01), isTrue);
  });

  test('rotated and shifted grout stays on the installation grid in world mm', () {
    const angle = 37 * math.pi / 180;
    const ax = 1500.0, ay = 1400.0, ox = 173.0, oy = -82.0;
    final quads = buildFloorTileGroutQuads(
      polygonMm: const [math.Point(0, 0), math.Point(4000, 0),
        math.Point(4000, 3500), math.Point(0, 3500)],
      anchorXMm: ax, anchorYMm: ay, directionDeg: 37,
      tileWidthMm: 600, tileHeightMm: 300, offsetXMm: ox,
      offsetYMm: oy, groutMm: 3, pattern: 'third',
    );
    expect(quads, isNotEmpty);
    math.Point<double> local(math.Point<double> p) {
      final dx = p.x - ax, dy = p.y - ay;
      return math.Point(dx * math.cos(angle) + dy * math.sin(angle),
          -dx * math.sin(angle) + dy * math.cos(angle));
    }
    for (final q in quads) {
      final a = local(q.pointsMm[0]), b = local(q.pointsMm[1]);
      final d = local(q.pointsMm[3]);
      final width = math.min(a.distanceTo(b), a.distanceTo(d));
      // Short clips at the perimeter may be narrower than the 3 mm strip.
      expect(width, lessThanOrEqualTo(3.00001));
      if ((a.x - b.x).abs() < 3.00001 &&
          (a.y - b.y).abs() < 1e-6 &&
          (a.y - d.y).abs() > 3) {
        final x = (a.x + b.x) / 2;
        final row = (((a.y + d.y) / 2 - oy) / 300).floor();
        final index = (x - ox - (row % 3) * 200) / 600;
        expect(index, closeTo(index.roundToDouble(), 1e-7));
      }
    }
  });

  test('grout overlay keeps a mobile-safe depth separation from floor', () {
    expect(zamerFloorSurfaceYM, greaterThan(0));
    expect(zamerFloorGroutYM, greaterThan(zamerFloorSurfaceYM));
    expect(zamerFloorGroutSeparationM, greaterThanOrEqualTo(0.002));
    expect(zamerFloorGroutSeparationM, lessThanOrEqualTo(0.003));
  });
}

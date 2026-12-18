import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/services/plan_viewport_link.dart';

void main() {
  const camera = PlanViewportSnapshot(
    centerXMm: 2000, centerYMm: 1500, pixelsPerMm: .1,
  );
  const viewport = Size(400, 600);
  test('world and screen coordinates round trip exactly', () {
    const world = Offset(3500, 2500);
    final pixel = camera.worldToScreen(world, viewport);
    expect(pixel, const Offset(350, 400));
    expect(camera.screenToWorld(pixel, viewport), world);
  });
  test('CAD and rendered view share the same visible extent', () {
    expect(camera.visibleWorldMm(viewport),
      const Rect.fromLTRB(0, -1500, 4000, 4500));
    final matrix = camera.toCanvasTransform(
      viewport: viewport, origin: const Offset(30, 40), mmToPx: .1,
    )!;
    final cad = MatrixUtils.transformPoint(matrix, const Offset(380, 290));
    expect(cad, camera.worldToScreen(const Offset(3500, 2500), viewport));
  });
  test('pinch zoom keeps the touched world point under the fingers', () {
    const before = Offset(250, 350);
    const after = Offset(280, 370);
    final world = camera.screenToWorld(before, viewport);
    final next = camera.transformGesture(
      focalBefore: before - viewport.center(Offset.zero),
      focalAfter: after - viewport.center(Offset.zero), scaleFactor: 2,
    );
    expect(next.worldToScreen(world, viewport), after);
  });
  test('zoomed-out XY scale survives a switch to another canvas', () {
    const origin = Offset(8000, 9000);
    for (final scale in [.28, .35, .75, 1.0, 2.8, 6.0]) {
      final matrix = Matrix4.identity()
        ..translate(200.0 - 8200 * scale, 300.0 - 9150 * scale)
        ..scale(scale, scale, 1.0);
      final saved = PlanViewportSnapshot.capture(
        viewport: viewport, origin: origin, mmToPx: .1, transform: matrix,
      )!;
      expect(saved.centerXMm, closeTo(2000, 1e-7));
      expect(saved.centerYMm, closeTo(1500, 1e-7));
      expect(saved.pixelsPerMm, closeTo(.1 * scale, 1e-10));
      const next = Size(360, 720);
      final restored = saved.toCanvasTransform(
        viewport: next, origin: Offset.zero, mmToPx: .1,
      )!;
      final hit = MatrixUtils.transformPoint(restored, const Offset(350, 250));
      final expected = saved.worldToScreen(const Offset(3500, 2500), next);
      expect((hit - expected).distance, lessThan(1e-7));
    }
  });

  test('invalid viewport cannot overwrite shared camera', () {
    expect(PlanViewportSnapshot.capture(
      viewport: const Size(double.infinity, 600), origin: Offset.zero,
      mmToPx: .1, transform: Matrix4.identity(),
    ), isNull);
    expect(camera.toCanvasTransform(
      viewport: viewport, origin: Offset.zero, mmToPx: double.nan,
    ), isNull);
  });
}

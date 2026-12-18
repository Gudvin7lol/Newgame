import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/services/plan_viewport_link.dart';

void main() {
  test('Linked top camera preserves world position under a pinch', () {
    const plan = PlanViewportSnapshot(centerXMm: 4000, centerYMm: 3000, pixelsPerMm: .05);
    const before = Offset(20, -40);
    const after = Offset(34, -22);
    final next = plan.transformGesture(focalBefore: before, focalAfter: after, scaleFactor: 2);
    expect(next.pixelsPerMm, .1);
    expect(next.centerXMm + after.dx / next.pixelsPerMm,
      closeTo(plan.centerXMm + before.dx / plan.pixelsPerMm, 1e-8));
    expect(next.centerYMm + after.dy / next.pixelsPerMm,
      closeTo(plan.centerYMm + before.dy / plan.pixelsPerMm, 1e-8));
  });

  test('top plan uses the same scale after a viewport resize', () {
    const plan = PlanViewportSnapshot(
      centerXMm: 0, centerYMm: 0, pixelsPerMm: .05,
    );
    for (final height in [500.0, 720.0]) {
      final visible = plan.visibleWorldMm(Size(360, height));
      expect(visible.height, closeTo(height / .05, 1e-8));
      expect(visible.width, closeTo(7200, 1e-8));
    }
  });
}

import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:zamer_app/renderer3d/orthographic_plan_camera.dart';
import 'package:zamer_app/services/plan_viewport_link.dart';

void main() {
  test('rendered wall base, furniture and wall top align with CAD', () {
    const origin = Offset(4100, -700);
    const center = Offset(3350, -230);
    for (final ppm in [.028, .1, .6]) {
      final plan = PlanViewportSnapshot(
        centerXMm: center.dx,
        centerYMm: center.dy,
        pixelsPerMm: ppm,
      );
      final camera = buildPlanCamera(
        plan,
        sceneCenterXMm: origin.dx,
        sceneCenterYMm: origin.dy,
      );
      for (final size in [const Size(360, 780), const Size(800, 360)]) {
        for (final delta in [Offset.zero, const Offset(95, -130),
          const Offset(-142, 84)]) {
          final screen = size.center(Offset.zero) + delta;
          final world = plan.screenToWorld(screen, size);
          final local = (world - origin) / 1000;
          for (final y in [0.0, .9, 2.7, 4.5]) {
            final uv = camera.projectToScreenUv(
              vm.Vector3(local.dx, y, local.dy), size,
            )!;
            // The overhead SceneView is presented with Transform.flip X.
            final pixel = Offset((1 - uv.x) * size.width, uv.y * size.height);
            expect((pixel - screen).distance, lessThan(.01));
          }
        }
      }
    }
  });
}

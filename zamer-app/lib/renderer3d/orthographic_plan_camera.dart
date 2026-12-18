import 'package:flutter_scene/scene.dart';
import 'package:vector_math/vector_math.dart' as vm;

import '../services/plan_viewport_link.dart';

/// The plan is in millimetres. Scene coordinates are metres relative to
/// the floor bounds' centre. Device pixel ratio is handled by SceneView.
OrthographicCamera buildPlanCamera(
  PlanViewportSnapshot plan, {
  required double sceneCenterXMm,
  required double sceneCenterYMm,
}) {
  assert(plan.valid);
  final x = (plan.centerXMm - sceneCenterXMm) / 1000;
  final z = (plan.centerYMm - sceneCenterYMm) / 1000;
  return OrthographicCamera(
    projection: OrthographicProjection(
      size: OrthographicSize.pixelsPerUnit(plan.pixelsPerMm * 1000),
      near: 0.1,
      far: 64,
    ),
    // Eye height only controls clipping. Pinch changes the scale above.
    position: vm.Vector3(x, 32, z),
    target: vm.Vector3(x, 0, z),
    up: vm.Vector3(0, 0, -1),
  );
}

import 'dart:convert';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/renderer3d/p91_plan.dart';
import 'package:zamer_app/renderer3d/native_project_scene.dart';
import 'package:zamer_app/renderer3d/zamer_scene_geometry.dart';
import 'package:zamer_app/services/plan_viewport_link.dart';
import 'package:zamer_app/services/demo_project_factory.dart';

void main() {
  test('P91 retains plan registration at every zoom and negative origin', () {
    final frame = P91PlanFrame(const ZamerSceneBounds(-9000, -6000, 1000, 3000));
    expect(frame.width * frame.height, lessThanOrEqualTo(4200000));
    for (final ppm in [.004, .1, .8]) {
      final camera = PlanViewportSnapshot(centerXMm: -3400, centerYMm: 1300,
          pixelsPerMm: ppm);
      const size = Size(400, 720);
      final rect = frame.destination(camera, size);
      expect(rect.center.dx, closeTo(200 - 600 * ppm, .0001));
      expect(rect.center.dy, closeTo(360 - 2800 * ppm, .0001));
      expect(rect.width, closeTo(11000 * ppm, .0001));
      expect(rect.height, closeTo(10000 * ppm, .0001));
    }
  });

  test('P91 object tiles are isolated and follow the current pose', () {
    final floor = DemoProjectFactory.create().floors.single;
    final scene = ZamerSceneGeometry.fromFloor(floor);
    final frame = P91PlanFrame(scene.bounds, scene.objects);
    expect(scene.objects, isNotEmpty);
    expect(frame.totalHeight, lessThanOrEqualTo(4096));
    for (var i = 0; i < frame.objects.length; i++) {
      final rect = frame.tile(i);
      expect(rect.top, greaterThanOrEqualTo(frame.height));
      expect(rect.bottom, lessThanOrEqualTo(frame.totalHeight));
      expect(rect.right, lessThanOrEqualTo(frame.width));
      for (var j = 0; j < i; j++) {
        expect(frame.tile(j).overlaps(rect), isFalse);
      }
    }
  });

  test('P91 uses exactly the 3D payload except for the top camera', () {
    final floor = DemoProjectFactory.create().floors.single;
    final scene = ZamerSceneGeometry.fromFloor(floor);
    final frame = P91PlanFrame(scene.bounds);
    final plan = jsonDecode(frame.packet(scene)) as Map<String, dynamic>;
    final camera = plan.remove('topPlanView');
    expect(camera['northUp'], isTrue);
    expect(camera['hideCeiling'], isTrue);
    expect(camera['width'], closeTo(frame.world.width, .0001));
    expect(plan['floors'], isNotEmpty);
    expect(plan, jsonDecode(NativeProjectScene.encode(scene)));
  });
}

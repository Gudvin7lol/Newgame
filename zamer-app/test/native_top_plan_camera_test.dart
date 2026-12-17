import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import '../lib/services/plan_viewport_link.dart';
import '../lib/renderer3d/native_project_scene.dart';

void main() {
  const camera = PlanViewportSnapshot(
    centerXMm: 1200, centerYMm: 2500, pixelsPerMm: .2,
  );
  test('native plan camera matches CAD extent without perspective', () {
    final packet = NativeProjectScene.topPlanCamera(camera, const Size(400, 800));
    expect(packet['center'], [1200.0, 2500.0]);
    expect(packet['width'], 2000.0);
    expect(packet['height'], 4000.0);
    expect(packet['northUp'], true);
    expect(packet['hideCeiling'], true);
  });
  test('invalid viewport is rejected', () {
    expect(() => NativeProjectScene.topPlanCamera(camera, Size.zero),
      throwsArgumentError);
    expect(() => NativeProjectScene.topPlanCamera(camera, const Size(double.infinity, 800)),
      throwsArgumentError);
  });
}

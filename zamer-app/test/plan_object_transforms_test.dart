import 'package:flutter_scene/scene.dart' show Node;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math.dart' as vm;
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/renderer3d/plan_object_transforms.dart';
import 'package:zamer_app/renderer3d/scene_fingerprint.dart';
import 'package:zamer_app/renderer3d/zamer_scene_geometry.dart';

void main() {
  test('drag, rotate and cancel update only the moving root', () {
    final chair = PlanObject(id: 'a', type: PlanObjectType.furniture,
        xMm: 1500, yMm: 2000, widthMm: 500, depthMm: 450);
    final sink = PlanObject(id: 'b', type: PlanObjectType.sanitary,
        xMm: 900, yMm: 200);
    final floor = FloorPlan(id: 'f', name: 'Test', planObjects: [chair, sink]);
    const bounds = ZamerSceneBounds(0, 0, 3000, 4000);
    final root = Node(name: 'chair')..position = vm.Vector3(0, .5, 0);
    final poses = PlanObjectTransforms()
      ..bind('a', root, .25)
      ..bind('b', Node(name: 'sink'), 0);
    final graph = ZamerSceneFingerprint.planGeometry(floor);
    final full = ZamerSceneFingerprint.of(floor);
    expect(poses.sync(floor, bounds), 2);
    expect(poses.sync(floor, bounds), 0);
    chair.xMm = 4100;
    chair.yMm = -300;
    chair.rotationDeg = 90;
    expect(ZamerSceneFingerprint.planGeometry(floor), graph);
    expect(ZamerSceneFingerprint.of(floor), isNot(full));
    expect(poses.sync(floor, bounds), 1);
    expect(root.position.x, closeTo(2.6, .00001));
    expect(root.position.y, closeTo(.5, .00001));
    expect(root.position.z, closeTo(-2.3, .00001));
    expect(root.rotation.y, closeTo(-.61343, .001));
    chair.xMm = 1500;
    chair.yMm = 2000;
    chair.rotationDeg = 0;
    expect(poses.sync(floor, bounds), 1);
    expect(root.position.x, 0);
    expect(root.position.z, 0);
    expect(ZamerSceneFingerprint.of(floor), full);
    chair.widthMm += 100;
    expect(ZamerSceneFingerprint.planGeometry(floor), isNot(graph));
  });
}

import 'package:flutter_test/flutter_test.dart';
import '../lib/models/models.dart';
import '../lib/renderer3d/zamer_scene_geometry.dart';

void main() {
  test('shared scene honors wall station instead of stale XY', () {
    final floor = FloorPlan(id: 'f', name: 'Test', nodes: [
      PlanNode(id: 'a', xMm: 100, yMm: 200),
      PlanNode(id: 'b', xMm: 100, yMm: 4200),
    ], walls: [
      PlanWall(id: 'w', startNodeId: 'a', endNodeId: 'b', thicknessMm: 150),
    ]);
    ElectricalPoint point(String id, double? station) => ElectricalPoint(
      id: id, type: ElectricalPointType.socket, xMm: 175, yMm: 900,
      wallId: 'w', wallOffsetMm: station, wallSide: -1, heightMm: 450,
    );
    floor.electricalPoints.addAll([
      point('saved', 1200), point('legacy', null), point('clamped', 5000),
    ]);
    final scene = ZamerSceneGeometry.fromFloor(floor);
    final saved = scene.electrical.firstWhere((p) => p.id == 'saved');
    final legacy = scene.electrical.firstWhere((p) => p.id == 'legacy');
    final clamped = scene.electrical.firstWhere((p) => p.id == 'clamped');
    expect(saved.xMm, closeTo(100, 0.001));
    expect(saved.yMm, closeTo(1400, 0.001));
    expect(saved.wallSide, -1);
    expect(saved.heightMm, 450);
    expect(legacy.yMm, closeTo(900, 0.001));
    expect(clamped.yMm, closeTo(4200, 0.001));
    expect(floor.electricalPoints.first.yMm, 900);
  });
}

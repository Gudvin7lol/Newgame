import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/renderer3d/native_project_scene.dart';
import 'package:zamer_app/renderer3d/zamer_scene_geometry.dart';

void main() {
  test('native scene preserves dimensions and cut wall pieces', () {
    final floor = FloorPlan(id: 'f', name: 'Native', defaultHeightMm: 2700)
      ..nodes.addAll([
        PlanNode(id: 'a', xMm: 0, yMm: 0),
        PlanNode(id: 'b', xMm: 4000, yMm: 0),
        PlanNode(id: 'c', xMm: 4000, yMm: 3000),
        PlanNode(id: 'd', xMm: 0, yMm: 3000),
      ])
      ..walls.addAll([
        PlanWall(id: 'w1', startNodeId: 'a', endNodeId: 'b', openings: [
          WallOpening(id: 'door', type: OpeningType.door,
            widthMm: 900, heightMm: 2100, offsetFromStartMm: 1200),
        ]),
        PlanWall(id: 'w2', startNodeId: 'b', endNodeId: 'c'),
        PlanWall(id: 'w3', startNodeId: 'c', endNodeId: 'd'),
        PlanWall(id: 'w4', startNodeId: 'd', endNodeId: 'a'),
      ]);
    final scene = ZamerSceneGeometry.fromFloor(floor);
    final data = jsonDecode(NativeProjectScene.encode(scene)) as Map<String, dynamic>;
    expect(data['version'], 1);
    expect(data['units'], 'mm');
    expect(data['axes'], 'planXZ_heightY');
    expect(data['bounds'], [0, 0, 4000, 3000]);
    final opening = (data['openings'] as List).single;
    expect(opening['width'], 900);
    expect(opening['center'], [1650, 0]);
    final pieces = (data['walls'] as List).where((w) => w['wallId'] == 'w1');
    expect(pieces.length, 3);
    expect(pieces.fold<double>(0, (sum, p) =>
      sum + (p['length'] as num) * (p['height'] as num)),
      closeTo(4000 * 2700 - 900 * 2100, 1));
    expect((data['floors'] as List).single['ceilingHeight'], 2700);
    expect(data['objects'], isEmpty);
  });
}

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/material_catalog.dart';
import 'package:zamer_app/renderer3d/native_project_scene.dart';
import 'package:zamer_app/renderer3d/zamer_scene_geometry.dart';

void main() {
  test('default material tint resolves to catalog color; explicit black is preserved', () {
    expect(NativeProjectScene.resolveMaterialColor(0, 'oak-natural'), 0xffd0ad7d);
    expect(NativeProjectScene.resolveMaterialColor(0, 'paint-warm-white'), 0xfff2efe8);
    expect(NativeProjectScene.resolveMaterialColor(0xff000000, 'oak-natural'), 0xff000000);
    expect(NativeProjectScene.resolveMaterialColor(0xffb5bba6, 'paint-warm-white'), 0xffb5bba6);
  });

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
    final surface = (data['floors'] as List).single;
    expect(surface['tint'], MaterialCatalog.byId(surface['material'] as String).color.toARGB32());
    expect(surface['ceilingColor'], MaterialCatalog.byId(surface['ceilingMaterial'] as String).color.toARGB32());
    for (final wall in data['walls'] as List) {
      expect(wall['color'], MaterialCatalog.byId(wall['material'] as String).color.toARGB32());
      for (final finish in wall['finishes'] as List) {
        expect(finish['color'], MaterialCatalog.byId(finish['material'] as String).color.toARGB32());
      }
    }
    expect(data['objects'], isEmpty);
  });
}

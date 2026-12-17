import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/material_catalog.dart';
import 'package:zamer_app/services/electrical_wall_elevation_service.dart';
import 'package:zamer_app/renderer3d/native_project_scene.dart';
import 'package:zamer_app/renderer3d/model_asset_catalog.dart';
import 'package:zamer_app/renderer3d/zamer_scene_geometry.dart';

void main() {
  test('native bed-160 orientation correction does not change other catalog models', () {
    final bed = ZamerModelAssetCatalog.byId('bed-160')!;
    final sofa = ZamerModelAssetCatalog.byId('sofa-3')!;
    expect(NativeProjectScene.nativeModelYaw(bed), 0);
    expect(NativeProjectScene.nativeModelYaw(sofa), sofa.yawCorrectionRad);
  });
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

    // Both drawing views consume the same mutable floor. Verify that a change
    // to the elevation height and to a plan point is seen on the next 3D open.
    final point = ElectricalPoint(id: 'light', type: ElectricalPointType.wallLight,
      xMm: 650, yMm: 25, wallId: 'w1', wallSide: 1, heightMm: 1800, powerW: 8);
    floor.electricalPoints.add(point);
    floor.electricalPoints.add(ElectricalPoint(id: 'ceiling', type: ElectricalPointType.ceilingLight,
      xMm: 2000, yMm: 1500));
    final room = floor.roomMetas.single;
    room.ceilingHeightMm = 2850;
    final updated = jsonDecode(NativeProjectScene.encode(ZamerSceneGeometry.fromFloor(floor))) as Map<String,dynamic>;
    final points = (updated['electrical'] as List).cast<Map<String,dynamic>>();
    final light = points.firstWhere((e) => e['id'] == 'light');
    final elevation = ElectricalWallElevationService.build(floor, 'w1', wallSide: 1).points.single;
    expect(light['center'], [elevation.uMm, 0]);
    expect(light['height'], elevation.zMm);
    expect(light['powerW'], 8);
    expect(points.firstWhere((e) => e['id'] == 'ceiling')['height'], 2815);
    point.xMm = 800; point.heightMm = 1950;
    final revised = jsonDecode(NativeProjectScene.encode(ZamerSceneGeometry.fromFloor(floor))) as Map<String,dynamic>;
    final moved = (revised['electrical'] as List).firstWhere((e) => e['id'] == 'light');
    expect(moved['center'], [800, 0]);
    expect(moved['height'], 1950);
  });
}

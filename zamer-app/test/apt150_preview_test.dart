import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zamer_app/services/project_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/apt150.dart';
import 'package:zamer_app/services/object_catalog.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/renderer3d/native_project_scene.dart';
import 'package:zamer_app/renderer3d/zamer_scene_geometry.dart';

void main() {
  test('APT150 is ordinary saved work and deletion does not reseed it', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ProjectStore();
    expect((await store.loadWithStatus()).fresh, isTrue);
    final project = Apt150.create();
    expect(project.stage, ProjectStage.active);
    project.name = 'Квартира после замера';
    await store.save([project]);
    final saved = await store.loadWithStatus();
    expect(saved.fresh, isFalse);
    expect(saved.projects.single.name, project.name);
    await store.save([]);
    final empty = await store.loadWithStatus();
    expect(empty.projects, isEmpty);
    expect(empty.fresh, isFalse);
  });
  test('APT150 opens with persistent wall models and connected lights', () {
    final floor = MeasureProject.fromJson(Apt150.create().toJson()).floors.single;
    final rooms = GeometryService.roomFaces(floor);
    expect(rooms,hasLength(9));
    expect(rooms.fold<double>(0,(sum,r)=>sum+r.areaM2),closeTo(150.02,.0001));
    expect(ObjectCatalog.placeable,hasLength(144));
    expect(ObjectCatalog.openings(OpeningType.window),hasLength(6));
    expect(ObjectCatalog.openings(OpeningType.door),hasLength(7));
    final scene=ZamerSceneGeometry.fromFloor(floor);
    final data=jsonDecode(NativeProjectScene.encode(scene)) as Map;
    expect(data['openings'],hasLength(18));
    for(final o in data['openings'] as List) {
      expect(o['modelAsset'],endsWith('.glb'));
    }
    expect(data['switchKeys'],hasLength(9));
    for (final k in data['switchKeys'] as List) {
      expect(k['lamps'],hasLength(1));
      expect(k['lamps'].single, startsWith('fixture:light'));
    }
    for(final o in data['objects'] as List) {
      expect(o['modelAsset'],endsWith('.glb'));
      expect(ObjectCatalog.fitsOpening(o['catalogId'] as String,OpeningType.door),isFalse);
    }
  });
}

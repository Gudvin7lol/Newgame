import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/renderer3d/native_project_scene.dart';
import 'package:zamer_app/renderer3d/zamer_scene_geometry.dart';
import 'package:zamer_app/services/demo_project_factory.dart';

void main() {
  test('walk exports each gang and references the original lamp only once', () {
    final floor = DemoProjectFactory.create().floors.single;
    final snapshot = NativeProjectScene.encode(ZamerSceneGeometry.fromFloor(floor));
    final data = jsonDecode(snapshot) as Map<String,dynamic>;
    final keys = (data['switchKeys'] as List).cast<Map<String,dynamic>>();
    expect(keys, hasLength(6));
    expect(keys.map((k) => k['point']).toSet(), hasLength(5));
    expect(keys.map((k) => k['group']).toSet(), hasLength(6));
    final pair = keys.where((k) => k['point']=='demo-switch-corridor').toList();
    expect(pair.map((k) => k['channel']), [1,2]);
    expect(pair.first['lamps'], ['fixture:demo-spot-corridor']);
    expect(pair.last['lamps'], ['fixture:demo-spot-bath']);
    expect((data['electrical'] as List).where((p) => p['type']=='ceilingLight'), isEmpty);
    floor.lightGroups.clear();
    final unbound = ZamerSceneGeometry.fromFloor(floor);
    expect(unbound.switchKeys.every((k) => (k['lamps'] as List).isEmpty), isTrue);
  });
}

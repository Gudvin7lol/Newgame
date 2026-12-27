import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/doorway_floor_service.dart';
import 'package:zamer_app/services/project_backup_service.dart';
import 'package:zamer_app/services/putty_takeoff.dart';

void main() {
  test('APT-150 portable project: 9 rooms, 46 items, 8 thresholds, net walls by room', () async {
    final map = jsonDecode(File('test/fixtures/apt150.json').readAsStringSync());
    final p = MeasureProject.fromJson(map as Map<String,dynamic>);
    final data = await ProjectBackupService.encodePortable(p);
    final f = ProjectBackupService.decodePortable(data).project.floors.single;
    final faces = GeometryService.roomFaces(f);
    expect(faces,hasLength(9));
    expect(f.planObjects,hasLength(46));
    expect(f.walls.expand((w)=>w.openings),hasLength(18));
    expect(faces.fold<double>(0,(sum,r)=>sum+r.areaM2),closeTo(150.02,.0001));
    expect(DoorwayFloorService.internalThresholdsM2(f,faces),closeTo(.912,.0001));
    const expected = [40.89,38.52,35.43,41.31,71.904,56.148,36.675,33.69,29.802];
    for (final room in PuttyRoom.collect([f])) {
      final id = f.roomMetaByKey(room.faceKey)!.id;
      expect(room.walls,closeTo(expected[int.parse(id.substring(1))-1],.0001),reason:room.name);
    }
    expect(f.roomMetas.firstWhere((r)=>r.id=='R07').materials.tileHeightMm,1200);
  });
}

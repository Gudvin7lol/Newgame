import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/floor_history.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/measure_resize.dart';
import 'package:zamer_app/services/precision_plan.dart';
import 'package:zamer_app/services/project_backup_service.dart';
import 'package:zamer_app/services/project_store.dart';

FloorPlan room() {
  final f = PrecisionPlan.preview(FloorPlan(id: '1',name: 'Этаж'),PlanEdit.room,[0,0,4000,3000,100,0]);
  f.walls.first.openings.add(WallOpening(id: 'door',type: OpeningType.door,
    offsetFromStartMm: 1100,widthMm: 900,heightMm: 2100));
  GeometryService.syncRoomMetadata(f);
  return f;
}

void main() {
  test('3200 survives local persistence and ZIP, history restores 4000 with door', () async {
    SharedPreferences.setMockInitialValues({});
    final store = ProjectStore();
    final f = room();
    final p = MeasureProject(id: 'apt', name: 'Квартира', floors: [f]);
    final history = FloorHistory()..record(jsonEncode(f.toJson()));
    await store.save([p]);
    final line = MeasureSpan.choices(f,f.walls.first).first;
    expect(line.mm,closeTo(4000,.001));
    final result = ResizePreview.build(f,line,3200,false);
    expect(result.valid,isTrue,reason:result.message);
    expect(f.walls.first.openings.single.offsetFromStartMm,1100);
    f.restoreFrom(result.floor!);
    history.record(jsonEncode(f.toJson()));
    await store.save([p]);
    final reopened = (await store.load()).single;
    final restored = ProjectBackupService.decodePortable(
        await ProjectBackupService.encodePortable(reopened)).project;
    for (final project in [reopened,restored]) {
      final g = project.floors.single;
      final wall = g.walls.first;
      expect(MeasureSpan.choices(g,wall).first.mm,closeTo(3200,.001));
      expect(wall.openings.single.id,'door');
      expect(g.nodeById(wall.startNodeId)!.xMm + wall.openings.single.offsetFromStartMm,closeTo(1100,.001));
      expect(g.dimensionRecords.values.single.valueMm,3200);
    }
    f.restoreFrom(FloorPlan.fromJson(jsonDecode(history.travel(-1)!) as Map<String,dynamic>));
    expect(MeasureSpan.choices(f,f.walls.first).first.mm,closeTo(4000,.001));
    expect(f.walls.first.openings.single.offsetFromStartMm,1100);
    expect(f.dimensionRecords,isEmpty);
  });

  test('each fixed end revalidates the door independently without mutating source', () {
    final f = room();
    final span = MeasureSpan.choices(f,f.walls.first).first;
    final before = jsonEncode(f.toJson());
    final a = ResizePreview.build(f,span,2400,true);
    final b = ResizePreview.build(f,span,2400,false);
    expect(a.valid,isTrue,reason:a.message);
    expect(b.valid,isFalse);
    expect(b.message,contains('Проём'));
    expect(jsonEncode(f.toJson()),before);
  });

  test('T junction follows chosen end, locked branch blocks only that direction', () {
    final f = room();
    final b = f.walls.first.endNodeId;
    f.nodes.add(PlanNode(id:'extra',xMm:4100,yMm:-900));
    f.walls.add(PlanWall(id:'branch',startNodeId:b,endNodeId:'extra'));
    final span = MeasureSpan.choices(f,f.walls.first).first;
    final result = ResizePreview.build(f,span,4200,true);
    expect(result.valid,isTrue,reason:result.message);
    expect(result.floor!.nodeById('extra')!.xMm,closeTo(4300,.001));
    expect(f.nodeById('extra')!.xMm,4100);
    f.nodes.add(PlanNode(id:'far',xMm:5500,yMm:-900));
    f.walls.add(PlanWall(id:'lock',startNodeId:'extra',endNodeId:'far',lockLength:true));
    expect(ResizePreview.build(f,span,4200,true).valid,isFalse);
    expect(ResizePreview.build(f,span,4200,false).valid,isTrue);
  });

  test('split face uses real corners, keeps 80 mm return and fixed joint', () {
    final f = room();
    final joint = GeometryService.divideWall(f, f.walls.first, 80);
    final short = f.walls.firstWhere((w) => (f.wallLengthMm(w)-80).abs()<.001);
    final span = MeasureSpan.choices(f,short).first;
    expect(span.mm,closeTo(4000,.001));
    final preview = ResizePreview.build(f,span,3900,true);
    expect(preview.valid,isTrue,reason:preview.message);
    expect(preview.floor!.nodeById(joint.id)!.xMm,80);
    expect(preview.floor!.wallLengthMm(preview.floor!.wallById(short.id)!),closeTo(80,.001));
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/work_board.dart';

import 'package:zamer_app/services/demo_project_factory.dart';
import 'package:zamer_app/services/work_generation_service.dart';
import 'package:zamer_app/services/estimate_service.dart';

import 'package:zamer_app/services/work_status_service.dart';
import 'package:flutter/material.dart';
import 'package:zamer_app/services/plan_viewport_link.dart';

import 'dart:math' as math;
import 'package:zamer_app/services/precision_plan.dart';
import 'package:zamer_app/services/wall_drawing_service.dart';
import 'package:zamer_app/widgets/room_survey.dart';
import 'package:zamer_app/widgets/plan_annotations.dart';
import 'package:zamer_app/services/floor_history.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/project_store.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

import 'package:zamer_app/services/plan_batch.dart';
import 'package:zamer_app/services/architectural_edit.dart';
import 'package:zamer_app/services/survey_geometry.dart' show SurveyGeometry;
import 'package:zamer_app/services/plan_dxf.dart';
import 'package:zamer_app/services/report_service.dart';
import 'package:zamer_app/services/measurement_review_service.dart';
import 'package:zamer_app/renderer3d/zamer_scene_geometry.dart';

void main() {
  FloorPlan rectangle([double angle=0])=>PrecisionPlan.preview(FloorPlan(id:'A',name:'A'),PlanEdit.room,[0,0,4000,3000,100,angle]);
  test('P2I long dangling branches and multiple components leave room boundaries intact',(){
    final f=rectangle();
    var last=f.nodes.first.id;
    for(int i=1;i<=2000;i++){
      final id='spine$i';
      f.nodes.add(PlanNode(id:id,xMm:-i*150.0,yMm:0));
      f.walls.add(PlanWall(id:'w$i',startNodeId:last,endNodeId:id));
      last=id;
    }
    expect(GeometryService.roomFaces(f).single.areaM2,closeTo(12,.001));
    final other=rectangle();
    for(final n in other.nodes){
      f.nodes.add(PlanNode(id:'extra-${n.id}',xMm:n.xMm+10000,yMm:n.yMm));
    }
    for(final w in other.walls){
      f.walls.add(w.copyWith(id:'extra-${w.id}',startNodeId:'extra-${w.startNodeId}',endNodeId:'extra-${w.endNodeId}'));
    }
    expect(GeometryService.roomFaces(f).length,2);
  });
  test('P2A measured fan triangulation preserves origin, checks redundant measurement and locks',(){
    for(final a in [0.0,35.0,90.0]){
      final f=rectangle(a),face=GeometryService.roomFaces(f).single;
      final lines=SurveyLine.lines(face);
      for(final l in lines){l.record(f,l.mm*1.1,DimensionSource.rangefinder);}
      final after=SurveyGeometry.preview(f,face);
      final result=GeometryService.roomFaces(after).single;
      expect(result.areaM2,closeTo(14.52,.01));
      expect(result.innerPolygon.first.distanceTo(face.innerPolygon.first),lessThan(.1));
      expect(face.areaM2,closeTo(12,.01));
      f.walls.first.lockLength=true;
      expect(()=>SurveyGeometry.preview(f,face),throwsStateError);
      f.walls.first.lockLength=false;
      lines.last.record(f,3000,DimensionSource.manual);
      expect(()=>SurveyGeometry.preview(f,face),throwsStateError);
      expect(MeasurementReviewService.review(f).any((v)=>v.deltaMm!=null),isTrue);
    }
  });
  test('P2B/F polygon, circular column and arch agree with takeoff and scene',(){
    final f=rectangle();
    final shaped=ArchitecturalEdit.profile(f,f.walls.first.id,[800,1800,-500,300,150]);
    expect(GeometryService.roomFaces(shaped).single.areaM2,greaterThan(12));
    expect(f.walls.length,4);
    final col=ArchitecturalEdit.insert(f,1,[800,900,450,900,2700,0]);
    final opening=WallOpening(id:'arch',type:OpeningType.door,widthMm:1000,heightMm:2100,offsetFromStartMm:500,construction:DoorConstruction.arch);
    col.walls.first.openings.add(opening);
    final face=GeometryService.roomFaces(col).single;
    expect(GeometryService.roomOpeningsAreaM2(col,face),closeTo(2.1-.5*(1-math.pi/4),.001));
    final scene=ZamerSceneGeometry.fromFloor(col);
    expect(scene.objects.single.depthMm,450);
    expect(scene.walls.length,greaterThan(16));
  });
  test('P2E CAD geometry, layer and DXF roundtrip',(){
    final f=rectangle();
    final a=DraftEntity('Линия',[const DraftPoint(0,0),const DraftPoint(100,0)],layer:'test');
    final b=DraftEntity('Линия',[const DraftPoint(0,0),const DraftPoint(0,100)]);
    f.drafts.addAll([a,b]);
    final d=DraftOps();d.selected.addAll([a,b]);
    d.join(f.drafts,'Скруглить',20);
    expect(a.points.first.x,closeTo(20,.001));
    expect(b.points.first.y,closeTo(20,.001));
    final data=PlanDxf.read(PlanDxf.write(f));
    expect(data.any((e)=>e.layer=='test'&&e.tool=='Дуга'),isTrue);
    expect(()=>PlanDxf.read('broken'),throwsFormatException);
    final p=ArchitecturalEdit.insert(f,0,[1000,900,200,200,2600,0]);
    final clone=PlanBatch.preview(p,{'p/${p.planObjects.single.id}'},120,200,0,true);
    expect(clone.planObjects.last.xMm,1120);
    expect(p.planObjects.length,1);
  });
  test('P2E nested offsets are atomic and preserve source geometry',(){
    final all=[DraftEntity('Прямоугольник',[const DraftPoint(0,0),const DraftPoint(100,50)]),
      DraftEntity('Окружность',[const DraftPoint(0,0),const DraftPoint(10,0)])];
    final ops=DraftOps();ops.selected.addAll(all);
    expect(()=>ops.offset(all,-15),throwsStateError);
    expect(all.length,2);
    ops.offset(all,10);
    expect(all[2].points.first,const DraftPoint(-10,-10));
    expect(all[3].points.last,const DraftPoint(20,0));
    expect(all.first.points.first,const DraftPoint(0,0));
  });
  test('P2C equal length snap with free bearing',(){
    final f=rectangle();
    final snap=WallDrawingService.snap(f,startNodeId:f.nodes.first.id,raw:const math.Point<double>(2461,3281),
      enabled:true,angleStepDegrees:0,constructionGuides:true,nodeCaptureMm:10,wallCaptureMm:12);
    expect(snap.guide,'Равная длина');
  });
  testWidgets('P2H A4 and A3 printable sets', (tester)async{
    await tester.runAsync(()async{
      for(final large in [false,true]){
        final bytes=await ReportService.drawingSet(DemoProjectFactory.create(),rectangle(),large,50);
        expect(ascii.decode(bytes.take(4).toList()),'%PDF');
      }
    });
  });

  test('P1C interior survey and revisions survive serialization',(){
    for(final a in [0.0,12.0,30.0,45.0,90.0]){
      final f=PrecisionPlan.preview(FloorPlan(id:'f',name:'A'),PlanEdit.room,[0,0,4000,3000,100,a],reference:1);
      final face=GeometryService.roomFaces(f).single;
      expect(face.areaM2,closeTo(12,.01));
      final lines=SurveyLine.lines(face);
      expect(lines.length,6);
      expect(lines.last.mm,closeTo(5000,1));
      lines.last.record(f,4990,DimensionSource.manual);
      lines.last.record(f,5005,DimensionSource.rangefinder);
      final saved=FloorPlan.fromJson(f.toJson());
      expect(saved.dimensionRecords[lines.last.key]!.history.single.valueMm,4990);
      expect(saved.dimensionRecords[lines.last.key]!.valueMm,5005);
    }
    for(final k in DoorConstruction.values){
      final o=WallOpening(id:'id',type:OpeningType.door,widthMm:900,heightMm:2000,offsetFromStartMm:100,construction:k,panes:3);
      final saved=WallOpening.fromJson(o.toJson());
      expect(saved.construction,k);
      expect(saved.sashCount,3);
    }
  });
  test('P1D independent annotation layer, transforms, lock and undo',(){
    final f=FloorPlan(id:'f',name:'A'),ops=DraftOps()..tool='Линия';
    ops.tap(f.drafts,const DraftPoint(0,0),1);
    ops.tap(f.drafts,const DraftPoint(100,50),1);
    ops.selected.add(f.drafts.single);
    final old=FloorPlan.fromJson(f.toJson());
    ops.transform(f.drafts,'Массив',100,50,5);
    expect(f.drafts.last.points.first,const DraftPoint(500,250));
    expect(f.drafts.length,6);
    ops.locked=true;
    ops.transform(f.drafts,'Удалить',0,0,0);
    expect(f.drafts.length,6);
    f.restoreFrom(old);
    expect(f.drafts.single.tool,'Линия');
    expect(f.walls,isEmpty);
  });
  test('P1E 500 edits with 100 undo, 100 redo and branch',(){
    final history=FloorHistory();
    for(int i=0;i<=500;i++)history.record('$i');
    expect(history.length,101);
    for(int i=499;i>=400;i--)expect(history.travel(-1),'$i');
    expect(history.travel(-1),isNull);
    for(int i=401;i<=500;i++)expect(history.travel(1),'$i');
    history.travel(-1);history.record('new');expect(history.travel(1),isNull);
    final p=DemoProjectFactory.create(),f=p.floors.first;
    for(int i=0;i<6;i++)FloorHistory.checkpoint(p,f,jsonEncode(f.toJson()),'test',automatic:true);
    expect(p.revisions.where((v)=>v.label.startsWith('Авто · ')).length,3);
  });
  test('P1E recover after primary and backup corruption',()async{
    SharedPreferences.setMockInitialValues({});
    final store=ProjectStore(),p=DemoProjectFactory.create();
    for(int i=0;i<3;i++){p.floors.first.notes='v$i';await store.save([p]);}
    final prefs=await SharedPreferences.getInstance();
    for(final key in ['zamer_projects_v3','zamer_projects_v3_backup'])await prefs.setString(key,'!');
    final result=await store.loadWithStatus();
    expect(result.recovered,isTrue);
    expect(result.projects.single.floors.first.notes,'v0');
  });
  test('P1B inside, outside and centre references produce identical room axes',(){
    final empty=FloorPlan(id:'test',name:'A');
    for(final ref in [-1,0,1]){
      final f=PrecisionPlan.preview(empty,PlanEdit.room,[0,0,4100.0-ref*100,3100.0-ref*100,100,30],reference:ref);
      expect(f.nodes.length,4);
      expect(f.walls.length,4);
      expect(f.wallLengthMm(f.walls.first),closeTo(4100,.01));
      final split=PrecisionPlan.preview(f,PlanEdit.divide,[2100],wallId:f.walls.first.id);
      expect(split.walls.length,5);
      expect(f.walls.length,4);
      final short=PrecisionPlan.preview(f,PlanEdit.divide,[40],wallId:f.walls.first.id);
      expect(short.walls.any((w)=>(short.wallLengthMm(w)-40).abs()<.001),isTrue);
      expect(()=>PrecisionPlan.preview(f,PlanEdit.divide,[.5],wallId:f.walls.first.id),throwsStateError);
    }
    expect(empty.nodes,isEmpty);
  });
  test('P1B centred resize and parallel wall preserve original geometry',(){
    final f=PrecisionPlan.preview(FloorPlan(id:'test',name:'A'),PlanEdit.room,[0,0,4000,3000,100,0]);
    final id=f.walls.first.id;
    final changed=PrecisionPlan.preview(f,PlanEdit.centre,[4300],wallId:id);
    expect(changed.wallLengthMm(changed.wallById(id)!),closeTo(4300,.1));
    expect(changed.nodeById(f.walls.first.startNodeId)!.xMm,closeTo(-100,.1));
    expect(PrecisionPlan.preview(f,PlanEdit.parallel,[-500],wallId:id).walls.length,5);
    expect(f.walls.length,4);
  });
  test('P1B grid respects the locked ray',(){
    final f=FloorPlan(id:'test',name:'A',nodes:[PlanNode(id:'n',xMm:0,yMm:0)]);
    final raw=WallDrawingService.lengthEndpoint(start:const math.Point<double>(0,0),lengthMm:997,angleDegrees:31);
    final target=WallDrawingService.snap(f,startNodeId:'n',raw:raw,angleStepDegrees:30,gridMm:25);
    expect(target.point.y,closeTo(500,.01));
  });
  test('100 viewport transfers retain the exact plan centre after an inset change',(){
    const a=Size(384,534),b=Size(384,290),origin=Offset(3200,3200);
    const ref=PlanViewportSnapshot(centerXMm:-7200.75,centerYMm:16912.25,pixelsPerMm:.019);
    var matrix=ref.toCanvasTransform(viewport:a,origin:origin,mmToPx:.1)!;
    for(var i=0;i<100;i++){
      final next=i.isEven?b:a;
      matrix=PlanViewportSnapshot.resizeCanvas(before:i.isEven?a:b,after:next,origin:origin,
        mmToPx:.1,transform:matrix)!;
      final camera=PlanViewportSnapshot.capture(viewport:next,origin:origin,mmToPx:.1,transform:matrix)!;
      expect(camera.centerXMm,closeTo(ref.centerXMm,1e-6));
      expect(camera.centerYMm,closeTo(ref.centerYMm,1e-6));
      expect(camera.pixelsPerMm,closeTo(ref.pixelsPerMm,1e-9));
    }
  });
  test('Recentring preserves a positive scale and hits exact endpoints',(){
    const a=PlanViewportSnapshot(centerXMm:-400,centerYMm:500,pixelsPerMm:.01);
    const b=PlanViewportSnapshot(centerXMm:800,centerYMm:100,pixelsPerMm:.25);
    expect(a.towards(b,0),same(a));
    expect(a.towards(b,.5).pixelsPerMm,closeTo(.05,1e-9));
    expect(a.towards(b,1),same(b));
  });
  test('Inspections and serial finishing keep predecessors ordered',(){
    final p=DemoProjectFactory.create();
    for(final r in p.floors.first.roomMetas){r.ceiling.finish='paint';}
    final plan=WorkGenerationService.preview(p,inspections:true,includeOptional:true,plasterDays:4,serialRooms:true);
    final tasks={for(final t in plan.tasks)t.id:t};
    expect(tasks.values.any((t)=>t.operationCode=='qc_plaster'),isTrue);
    for(final t in plan.tasks){
      for(final id in t.requiredPredecessorIds){
        expect(t.start.isAfter(tasks[id]!.finish),isTrue,reason:'${t.title} after ${tasks[id]!.title}');
      }
    }
  });
  test('Curing starts at actual acceptance',(){
    final board=DemoProjectFactory.create().workBoard;
    final d=DateTime(2026,12,21);
    final a=WorkTask(id:'a',title:'A',quantity:1,unit:'м²',hours:2,start:d,finish:d,done:1,accepted:1,acceptedAt:d);
    final b=WorkTask(id:'b',title:'B',quantity:1,unit:'м²',hours:2,start:d,finish:d,lagDays:2,requiredPredecessorIds:['a']);
    board.tasks.addAll([a,b]);
    expect(WorkStatusService.canStart(board,b,at:d),isFalse);
    expect(WorkStatusService.canStart(board,b,at:board.calendar.firstDayAfter(d,2)),isTrue);
  });
  test('Shared packs are charged once across rooms',(){
    final p=DemoProjectFactory.create();
    final norms=EstimateService.consumption(p);
    for(final l in EstimateService.buildPurchases(p,norms:norms).lines){p.unitPrices[l.key]=100;}
    final costs=<String,double>{};
    final estimate=EstimateService.buildPurchases(p,norms:norms,roomCosts:costs);
    expect(costs.length,greaterThan(1));
    expect(costs.values.reduce((a,b)=>a+b),closeTo(estimate.pricedTotal,.001));
  });

  test('Ceiling finishes wait for dusty work across rooms and propagate to handover',(){
    final p=DemoProjectFactory.create();
    for(final room in p.floors.first.roomMetas){room.ceiling.finish='paint';}
    final batch=WorkGenerationService.preview(p,begin:DateTime(2026,12,21),includeOptional:true);
    final dusty=batch.tasks.where((t)=>const {'wall_putty','floor_tile','demolition','screed','electrical_rough'}.contains(t.operationCode));
    expect(dusty.map((t)=>t.roomId).toSet().length,greaterThan(1));
    expect(batch.tasks.any((t)=>t.operationCode=='ceiling_paint'),isTrue);
    final tasks={for(final t in batch.tasks)t.id:t};
    for(final t in batch.tasks){
      if(t.operationCode=='ceiling_paint'){
        expect(dusty.every((d)=>t.start.isAfter(d.finish)),isTrue);
      }
      for(final id in t.requiredPredecessorIds){
        expect(t.start.isAfter(tasks[id]!.finish),isTrue,reason:'${t.operationCode} after $id');
      }
      expect(t.start,t.baselineStart);
    }
    expect(p.workBoard.tasks,isEmpty);
  });
  test('Amended ceiling quantities drive labor and paint without duplicate charges',(){
    final p=DemoProjectFactory.create();
    for(final room in p.floors.first.roomMetas){room.ceiling.finish='paint';}
    final plan=WorkGenerationService.preview(p);
    for(final t in plan.tasks.where((t)=>t.operationCode=='ceiling_paint')){
      t.quantity=10;
      t.quantityOverride=true;
      p.workBoard.tasks.add(t);
    }
    final count=p.workBoard.tasks.length;
    expect(count,greaterThan(1));
    expect(EstimateService.buildWork(p).lines.singleWhere((l)=>l.name=='Покраска потолка').quantity,10*count);
    expect(EstimateService.buildPurchases(p).lines.singleWhere((l)=>l.name=='Краска потолка').quantity,2*count);
  });
  test('Room allocation matches priced labor including common work',(){
    final p=DemoProjectFactory.create();
    for(final line in EstimateService.buildWork(p).lines){p.workRates[line.key]=125.5;}
    final rooms=<String,double>{};
    final estimate=EstimateService.buildWork(p,roomCosts:rooms);
    expect(rooms.length,greaterThan(1));
    expect(rooms.values.reduce((a,b)=>a+b),closeTo(estimate.pricedTotal,.001));
  });

  test('Visible tenths close exact balances without changing measured quantities',(){
    final t=WorkTask(id:'a',title:'Стены',quantity:13.24,unit:'м²',hours:2,
      start:DateTime(2026),finish:DateTime(2026));
    expect(t.afterAdding(13.3),isNull);
    expect(t.afterAdding(double.nan),isNull);
    expect(t.afterAdding(13.2),13.24);
    t.done=4.37;
    expect(t.visibleBalance,8.8);
    t.done=t.afterAdding(8.8)!;
    expect(t.complete,isTrue);
    expect(t.progress,1);
    expect(t.quantity,13.24);
    t.quantity=13.26;
    t.done=0;
    expect(t.afterAdding(13.3),13.26);
  });
  test('Project status survives persistence and older projects remain active',(){
    final p=MeasureProject(id:'p',name:'Квартира',stage:ProjectStage.paused);
    expect(MeasureProject.fromJson(p.toJson()).stage,ProjectStage.paused);
    expect(MeasureProject.fromJson(p.toJson()..remove('stage')).stage,ProjectStage.active);
  });
}
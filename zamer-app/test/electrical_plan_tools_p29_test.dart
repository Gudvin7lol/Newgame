import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_plan_tools.dart';
import 'package:zamer_app/services/electrical_light_control_service.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/widgets/electrical_auto_routes_view.dart';

ElectricalPoint point(FloorPlan f,String id) => f.electricalPoints.singleWhere((p)=>p.id==id);
FloorPlan linked() {
  final f=electricalLabFixture();
  final key=ElectricalLightControlService.options(point(f,'s1')).single;
  f.lightGroups.add(ElectricalLightGroup(id:'g',name:'Кухня',pointId:'s1',
    mechanismId:key.mechanismId,channel:1,lightIds:['l1','l2']));
  return f;
}

class _Labels implements Canvas {
  final pills=<RRect>[];
  @override
  void drawRRect(RRect rect,Paint paint) {
    if (paint.color.toARGB32()==0xF0222428) pills.add(rect);
  }
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

void main() {
  testWidgets('P29 identical light and wall dimension backgrounds',(t) async {
    final f=electricalLabFixture();
    final heights=<double>{};
    for (final id in ['l2','r3','s1']) {
      final labels=_Labels();
      final p=ElectricalPlanPainter(floor:f,scale:.07,origin:const Offset(64,100),
        cornerDimensions:true,faceMarkers:true,selectedPointId:id,detailedMountingDimensions:true,
        overlayOnly:true,showPointLabels:false);
      p.paint(labels,const Size(800,800));
      expect(labels.pills.length,2,reason:id);
      for (final r in labels.pills) {
        expect(r.tlRadiusX,5);
        heights.add(r.height.roundToDouble());
      }
    }
    expect(heights.length,1);
  });

  test('P29 single cable plane and reserve do not leak to other routes',(){
    final f=electricalLabFixture();
    final s=PlanCableSession(f);
    s.select('l1');
    s.setPlane(false);
    s.settings(-45,200);
    expect(s.level,-45);
    expect(s.cable!.explicitReserveMm,200);
    s.select('r2');
    expect(s.top,isTrue);
    expect(s.cable!.explicitReserveMm,isNull);
    final j=PlanCableSession(s.preview,journal:true);
    j.hit('l1',Offset.zero);
    expect(j.top,isFalse);
    expect(j.level,-45);
    j.settings(-60,300);
    expect(j.level,-60);
    j.reset();
    expect(j.level,-45);
    expect(j.cable!.explicitReserveMm,200);
  });
  test('P29 convert and revert a connected switch without losing lights',(){
    final f=linked();
    final next=ElectricalPoint.fromJson(point(f,'s1').toJson());
    PlanTools.variant(next,'switch.twoWay');
    final pair=PlanTools.convert(f,next,partner:'s2');
    expect(f.lightGroups.single.controllers.length,1);
    expect(ElectricalLightControlService.validGroups(pair).single.controllers.length,2);
    expect(pair.lightGroups.single.lightIds,['l1','l2']);
    PlanTools.variant(next,'switch.one');
    final one=PlanTools.convert(pair,next);
    expect(ElectricalLightControlService.validGroups(one).single.lightIds,['l1','l2']);
    expect(one.lightGroups.single.controllers.length,1);
    expect(PlanTools.remove(pair,'s2').lightGroups,isEmpty);
    expect(PlanTools.remove(f,'l1').lightGroups.single.lightIds,['l2']);
  });

  test('P29 room candidates are unique after JSON reload',(){
    final f=electricalLabFixture();
    final boxes=PlanTools.boxes(f);
    expect(boxes,isNotEmpty);
    expect(boxes.every((p)=>p.wallId==null && p.heightMm==f.defaultHeightMm),isTrue);
    f.electricalPoints.addAll(boxes);
    expect(PlanTools.boxes(FloorPlan.fromJson(f.toJson())),isEmpty);
  });

  test('P29 cable catalogue and saved route changes stay in preview',(){
    final f=electricalLabFixture();
    final s=PlanCableSession(f);
    s.select('l1');
    expect(s.cable!.cableSpec,PlanCables.light);
    s.select('r2');
    expect(s.cable!.cableSpec,PlanCables.socket);
    s.setSpec(PlanCables.power[2]);
    final saved=PlanCableSession(FloorPlan.fromJson(s.preview.toJson()),journal:true);
    saved.hit('r2',Offset.zero);
    expect(saved.cable!.cableSpec,PlanCables.power[2]);
    saved.setSpec(PlanCables.socket);
    expect(s.cable!.cableSpec,PlanCables.power[2]);
    expect(f.electricalNetwork,isNull);
    expect(PlanCables.suggest(ElectricalPoint(id:'d',type:ElectricalPointType.dataSocket,xMm:0,yMm:0)),PlanCables.data);
    expect(PlanCables.suggest(ElectricalPoint(id:'t',type:ElectricalPointType.tvSocket,xMm:0,yMm:0)),PlanCables.tv);
  });

  Future<void> start(WidgetTester t, FloorPlan f, Future<void> Function() save) async {
    t.view.physicalSize = const Size(360,780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(ElectricalLabApp(floor:f,onChanged:save));
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String key) async {
    final finder = find.byKey(ValueKey(key));
    await t.tap(finder);
    await t.pumpAndSettle();
  }


  final canvas=find.byWidgetPredicate((w)=>w is CustomPaint && w.painter is ElectricalPlanPainter);
  ElectricalPlanPainter painter(WidgetTester t)=>t.widget<CustomPaint>(canvas).painter! as ElectricalPlanPainter;
  Future<void> pick(WidgetTester t,ElectricalPoint p) async {
    await t.tapAt(t.getTopLeft(canvas)+painter(t).marker(p));
    await t.pumpAndSettle();
  }

  testWidgets('P29 pair on the plan then remove linked switch and undo',(t) async {
    final f=linked();
    await start(t,f,() async {});
    await pick(t,point(f,'s1'));
    await tap(t,'light-switch-type');
    await tap(t,'light-type-switch.twoWay');
    await pick(t,point(f,'s2'));
    expect(f.lightGroups.single.controllers.length,2);
    await tap(t,'electrical-fan-delete');
    await t.tap(find.widgetWithText(FilledButton,'Удалить'));
    await t.pumpAndSettle();
    expect(f.lightGroups,isEmpty);
    expect(point(f,'l1').id,'l1');
    await t.tap(find.byTooltip('Назад'));
    await t.pumpAndSettle();
    expect(ElectricalLightControlService.validGroups(f).single.controllers.length,2);
    expect(t.takeException(),isNull);
  });

  testWidgets('P29 box preview, exclude one and save, routes share plan',(t) async {
    final f=electricalLabFixture();
    await start(t,f,() async {});
    final boxes=PlanTools.boxes(f);
    await tap(t,'electrical-direct-route');
    await tap(t,'plan-boxes');
    expect(f.electricalPoints.where((p)=>p.type==ElectricalPointType.junctionBox),isEmpty);
    await pick(t,boxes.first);
    await tap(t,'apply-boxes');
    expect(f.electricalPoints.where((p)=>p.type==ElectricalPointType.junctionBox).length,boxes.length-1);
    await tap(t,'electrical-direct-route');
    await tap(t,'plan-auto-routes');
    expect(Navigator.of(t.element(canvas)).canPop(),isFalse);
    expect(painter(t).show3dRoutes,isTrue);
    await pick(t,point(f,'l1'));
    await tap(t,'plan-spec');
    await tap(t,'spec-${PlanCables.light}');
    await tap(t,'auto-route-save');
    expect(painter(t).show3dRoutes,isTrue);
    expect(f.electricalNetwork!.cables,isNotEmpty);
    expect(t.takeException(),isNull);
  });
}

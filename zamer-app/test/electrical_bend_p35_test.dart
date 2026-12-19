import 'package:zamer_app/services/electrical_route_bend.dart';
import 'package:zamer_app/services/electrical_route_service.dart';
import 'package:zamer_app/services/electrical_schemes.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_route_3d.dart';
import 'package:zamer_app/services/electrical_generation.dart';
import 'package:zamer_app/services/electrical_light_control_service.dart';
import 'package:zamer_app/services/electrical_plan_tools.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';

import 'package:zamer_app/models/electrical_network.dart';
ElectricalPoint point(FloorPlan f,String id)=>f.electricalPoints.firstWhere((p)=>p.id==id);
ElectricalLightControlRef key(FloorPlan f,String id,[int i=0])=>
    ElectricalLightControlService.options(point(f,id))[i].ref;
void connect(FloorPlan f,String lamp,List<ElectricalLightControlRef> refs){
  f.lightGroups.add(ElectricalLightGroup(id:'g$lamp',name:'Свет $lamp',pointId:refs.first.pointId,
    mechanismId:refs.first.mechanismId,channel:refs.first.channel,
    additionalControllers:refs.skip(1),lightIds:[lamp]));
}
void main(){
  final plan = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is ElectricalPlanPainter);
  ElectricalPlanPainter paint(WidgetTester t) =>
      t.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter;

  Future<void> start(WidgetTester t, FloorPlan f, Future<void> Function() save) async {
    t.view.physicalSize = const Size(360, 780);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(ElectricalLabApp(floor: f, onChanged: save));
    await t.pumpAndSettle();
  }

  Future<void> tapPoint(WidgetTester t, FloorPlan f, String id) async {
    final p = f.electricalPoints.firstWhere((p) => p.id == id);
    await t.tapAt(t.getTopLeft(plan) + paint(t).marker(p));
    await t.pumpAndSettle();
  }

  Future<void> press(WidgetTester t, String key) async {
    await t.tap(find.byKey(ValueKey(key)));
    await t.pumpAndSettle();
  }
  FloorPlan chain(){
    final f=electricalLabFixture();
    PlanTools.variant(point(f,'s1'),'switch.twoWay');
    PlanTools.variant(point(f,'s2'),'switch.twoWay');
    PlanTools.variant(point(f,'s3'),'switch.intermediate');
    connect(f,'l1',[key(f,'s1'),key(f,'s3'),key(f,'s2')]);
    return f;
  }
  FloorPlan wired(){
    final f=chain();
    final branch=ElectricalGeneration(f).branches.firstWhere((b)=>b.endpoints.contains('l1'));
    f.electricalPoints.add(branch.box);
    final net=ElectricalNetwork();
    final next=ElectricalGeneration.forBox(f,net,box:branch.box.id,sourcePanel:'panel',
      line:branch.network.circuits.single.generatedLineId!);
    expect(net.cables,isEmpty);
    expect(next.terminals.where((t)=>t.mark.contains('· T')).length,4);
    expect(next.cables.length,5);
    f.electricalNetwork=next;
    return f;
  }
  ElectricalCableRecord target(FloorPlan f)=>f.electricalNetwork!.cables.firstWhere((c)=>c.toPointId=='s1');
  test('P35 perpendicular drag snaps and undo restores original route metadata',(){
    final f=wired();
    final c=target(f)..explicitReserveMm=280;
    final old=f.toJson();
    final e=RouteBend(f,c.id,'s1');
    final start=e.mid(e.leg),horizontal=e.horizontal;
    final original=e.route.toJson();
    final a=e.route.vertices.first,b=e.route.vertices.last;
    expect(e.hit(start,10),e.leg);
    e.begin(e.leg,start);
    e.move(start+(horizontal?const Offset(0,126):const Offset(126,0)));
    expect((e.mid(e.leg)-start).distance,closeTo(150,.01));
    e.end(cancel:true);
    expect(e.route.toJson(),original);
    expect(e.changed,isFalse);
    e.nudge(1);
    expect(e.route.followPlaneMm,isNull);
    expect(e.route.source,ElectricalPathSource.drawing);
    expect(e.route.vertices.first.toJson(),a.toJson());
    expect(e.route.vertices.last.toJson(),b.toJson());
    expect(e.cable.explicitReserveMm,280);
    expect(f.toJson(),old);
    final edited=e.route.toJson();
    e.undo();expect(e.route.toJson(),original);
    e.redo();expect(e.route.toJson(),edited);
    final copy=FloorPlan.fromJson(e.preview.toJson());
    expect(ElectricalRouteService.measureCable(copy,target(copy)).geometricMm,e.total);
    expect(copy.electricalNetwork!.terminals.map((t)=>t.toJson()).toList(),
      f.electricalNetwork!.terminals.map((t)=>t.toJson()).toList());
  });
  test('P35 measured and shared paths stay untouched',(){
    final f=wired(),net=f.electricalNetwork!;
    final c=target(f),r=net.routes3d.firstWhere((p)=>p.id==c.route3dId);
    r.source=ElectricalPathSource.measured;
    expect(()=>RouteBend(f,c.id,'s1'),throwsFormatException);
    r.source=ElectricalPathSource.unspecified;
    net.cables.firstWhere((p)=>p.id!=c.id).route3dId=c.route3dId;
    expect(()=>RouteBend(f,c.id,'s1'),throwsFormatException);
  });
  testWidgets('P35 inline route save, no side effects on cancel',(t)async{
    final f=wired();
    var saves=0;
    await start(t,f,()async{saves++;});
    final before=f.toJson();
    await tapPoint(t,f,'s1');
    await press(t,'edit-path');
    await press(t,'bend-plus');
    expect(f.toJson(),before);
    await t.tap(find.byType(BackButton).first);
    await t.pumpAndSettle();
    expect(saves,0);
    await press(t,'edit-path');
    await press(t,'bend-plus');
    await press(t,'bend-save');
    expect(saves,1);
    expect(f.toJson(),isNot(equals(before)));
    expect(paint(t).selectedPointId,'s1');
    expect(t.takeException(),isNull);
  });
  testWidgets('P35 touch drag moves the highlighted span rather than the floor',(t)async{
    final f=wired();
    await start(t,f,()async{fail('unexpected save');});
    await tapPoint(t,f,'s1');
    await press(t,'edit-path');
    final p=paint(t);
    final edit=RouteBend(f,target(f).id,'s1');
    final center=t.getTopLeft(plan)+p.origin+edit.mid(edit.leg)*p.scale;
    final gesture=await t.startGesture(center);
    await gesture.moveBy(edit.horizontal?const Offset(0,32):const Offset(32,0));
    await t.pump();
    await gesture.moveBy(edit.horizontal?const Offset(0,10):const Offset(10,0));
    await gesture.up();
    await t.pumpAndSettle();
    expect(paint(t).origin,p.origin);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('bend-save'))).onPressed,isNotNull);
    expect(t.takeException(),isNull);
  });
  testWidgets('P35 wiring exposes linked box and DIN position',(t)async{
    final f=wired(),data=PanelPlan(f);
    final i=data.lines.indexWhere((l)=>l.pointIds.contains('l1'));
    final box=f.electricalNetwork!.terminals.first.junctionPointId;
    await start(t,f,()async{fail('unexpected save');});
    await press(t,'electrical-view-board');
    await press(t,'electrical-board-tab-wiring');
    expect(find.textContaining('Рейка 1'),findsWidgets);
    final id='scheme-box-$i-$box';
    await t.ensureVisible(find.byKey(ValueKey(id)));
    await t.pumpAndSettle();
    await press(t,id);
    expect(find.byKey(const ValueKey('box-trace')),findsOneWidget);
    expect(t.takeException(),isNull);
  });
}

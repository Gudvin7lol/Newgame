import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_route_3d.dart';
import 'package:zamer_app/services/electrical_generation.dart';
import 'package:zamer_app/services/electrical_light_control_service.dart';
import 'package:zamer_app/services/electrical_plan_tools.dart';
import 'package:zamer_app/services/electrical_network_service.dart';
import 'package:zamer_app/services/electrical_route_service.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';

ElectricalPoint point(FloorPlan f,String id)=>f.electricalPoints.firstWhere((p)=>p.id==id);
ElectricalLightControlRef key(FloorPlan f,String id,[int i=0])=>
    ElectricalLightControlService.options(point(f,id))[i].ref;
void connect(FloorPlan f,String lamp,List<ElectricalLightControlRef> refs){
  f.lightGroups.add(ElectricalLightGroup(id:'g$lamp',name:'Свет $lamp',pointId:refs.first.pointId,
    mechanismId:refs.first.mechanismId,channel:refs.first.channel,
    additionalControllers:refs.skip(1),lightIds:[lamp]));
}
void main() {
  test('P31 preview, confirmation, reload and second generation do not duplicate routes',(){
    final f=electricalLabFixture();
    final before=f.toJson();
    final g=ElectricalGeneration(f);
    expect(g.branches,isNotEmpty,reason:g.skipped.join('; '));
    expect(g.branches.expand((b)=>b.endpoints),containsAll(['r1','r2','r3','r4','r5']));
    expect(g.ready,isFalse);
    expect(()=>g.apply(f),throwsFormatException);
    expect(f.toJson(),before);
    final b=g.branches.first;
    g.toggle(b);
    expect(g.preview.electricalNetwork!.circuits.any((c)=>c.id==b.circuit),isFalse);
    g.toggle(b);
    g.confirmed=true;
    final next=g.apply(f);
    expect(next.electricalNetwork!.routes3d.length,g.cableCount);
    expect(next.electricalNetwork!.terminals.length,g.spliceCount);
    expect(ElectricalNetworkService.inspect(next).where((e)=>e.severity==ElectricalNetworkSeverity.error),isEmpty);
    final second=ElectricalGeneration(next);
    expect(second.branches,isEmpty);
    expect(second.preview.toJson(),next.toJson());
    f.name='Edited';
    expect(()=>g.apply(f),throwsFormatException);
  });

  test('P31 free boxes, optional local switches and stale links',(){
    final f=electricalLabFixture();
    f.electricalPoints.addAll(PlanTools.boxes(f));
    final g=ElectricalGeneration(f)..suggest=true..rebuild();
    expect(g.branches.any((b)=>!b.isNew),isTrue);
    expect(g.branches.map((b)=>b.box.id).toSet().length,g.branches.length);
    final b=g.branches.firstWhere((b)=>b.suggestion!=null);
    expect(g.preview.lightGroups,isNotEmpty);
    expect(f.lightGroups,isEmpty);
    g.toggle(b);
    expect(g.preview.lightGroups.any((v)=>v.id==b.suggestion!.id),isFalse);
    g.toggle(b);
    final copy=g.preview;
    expect(ElectricalGeneration.stale(copy,g.design),isEmpty);
    copy.lightGroups.clear();
    expect(ElectricalGeneration.stale(copy,g.design),isNotEmpty);
  });

  test('P31 two keys keep the two returns isolated',(){
    final f=electricalLabFixture();
    point(f,'s1').modules..clear()..add(ElectricalModuleType.switch2);
    f.electricalPoints.add(ElectricalPoint(id:'l6',type:ElectricalPointType.ceilingLight,xMm:2400,yMm:1200,heightMm:2700));
    connect(f,'l1',[key(f,'s1')]);
    connect(f,'l6',[key(f,'s1',1)]);
    final branch=ElectricalGeneration(f).branches.singleWhere((b)=>b.endpoints.contains('l1'));
    final returns=branch.network.terminals.where((t)=>t.mark.contains('L′')).toList();
    expect(returns.length,2);
    expect(returns.first.members.map((e)=>e.key).toSet().intersection(returns.last.members.map((e)=>e.key).toSet()),isEmpty);
    expect(branch.network.cables.where((c)=>c.toPointId=='s1').length,1);
  });

  for(final cross in [false,true]){
    test('P31 multiway topology, intermediate = $cross',(){
      final f=electricalLabFixture();
      PlanTools.variant(point(f,'s1'),'switch.twoWay');
      PlanTools.variant(point(f,'s2'),'switch.twoWay');
      if(cross)PlanTools.variant(point(f,'s3'),'switch.intermediate');
      connect(f,'l1',[key(f,'s1'),if(cross)key(f,'s3'),key(f,'s2')]);
      final g=ElectricalGeneration(f);
      final b=g.branches.singleWhere((b)=>b.endpoints.contains('l1'));
      expect(b.network.terminals.where((t)=>t.mark.contains('· T')).length,cross?4:2);
      expect(b.network.cables.length,cross?5:4);
      expect(g.error,isNull);
      final all=b.network.terminals.expand((t)=>t.members).map((r)=>r.key).toList();
      expect(all.toSet().length,all.length);
      expect(all.length,b.network.cables.expand((c)=>c.cores).length);
    });
  }

  test('P31 moved endpoints recalculate generated paths only and retain reserve',(){
    final f=electricalLabFixture();
    final g=ElectricalGeneration(f)..confirmed=true;
    final next=g.apply(f);
    final b=g.branches.first;
    final n=next.electricalNetwork!;
    final c=n.cables.first..explicitReserveMm=350;
    final before=n.routes3d.first.toJson();
    point(next,b.box.id).xMm+=160;
    expect(ElectricalRouteService.followMovedPoints(next),b.network.cables.length);
    final m=ElectricalRouteService.measureCable(next,c);
    expect(m.reserveMm,350);
    expect(n.routes3d.first.toJson(),isNot(before));
    expect(ElectricalRouteService.followMovedPoints(next),0);
    final measured=n.routes3d.first..source=ElectricalPathSource.measured;
    final stored=measured.toJson();
    point(next,b.box.id).yMm+=170;
    expect(ElectricalRouteService.followMovedPoints(next),b.network.cables.length-1);
    expect(n.routes3d.first.toJson(),stored);
    expect(()=>ElectricalRouteService.measureCable(next,c),throwsFormatException);
  });

  test('P31 manual runs and missing panel are protected',(){
    final f=electricalLabFixture();
    f.electricalRuns.add(ElectricalRun(id:'hand',startPointId:'r1',endPointId:'r2',cable:'manual',routeMode:'orthogonal'));
    final g=ElectricalGeneration(f);
    expect(g.branches.any((b)=>b.endpoints.contains('r1') || b.endpoints.contains('r2')),isFalse);
    f.electricalPoints.removeWhere((p)=>p.id=='panel');
    expect(ElectricalGeneration(f).branches,isEmpty);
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
    await t.ensureVisible(finder);
    await t.pumpAndSettle();
    await t.tap(finder);
    await t.pumpAndSettle();
  }


  final canvas=find.byWidgetPredicate((w)=>w is CustomPaint && w.painter is ElectricalPlanPainter);
  ElectricalPlanPainter painter(WidgetTester t)=>t.widget<CustomPaint>(canvas).painter! as ElectricalPlanPainter;
  testWidgets('P31 phone plan cancel, review, save and undo',(t)async{
    final f=electricalLabFixture();
    final before=f.toJson();
    var saves=0;
    await start(t,f,()async{saves++;});
    await tap(t,'electrical-direct-route');
    await tap(t,'plan-generate');
    expect(painter(t).show3dRoutes,isTrue);
    expect(painter(t).floor.electricalNetwork!.cables,isNotEmpty);
    expect(f.electricalNetwork,isNull);
    expect(t.widget<FilledButton>(find.byKey(const ValueKey('generate-save'))).onPressed,isNull);
    await t.pageBack();
    await t.pumpAndSettle();
    expect(f.toJson(),before);
    expect(saves,0);
    await tap(t,'electrical-load-inventory');
    await tap(t,'electrical-generate');
    await tap(t,'generate-lights');
    await tap(t,'generate-confirm');
    await tap(t,'generate-save');
    expect(saves,1);
    expect(f.electricalNetwork!.terminals,isNotEmpty);
    expect(f.lightGroups,isNotEmpty);
    await t.tap(find.byTooltip('Назад'));
    await t.pumpAndSettle();
    expect(saves,2);
    expect(f.toJson(),before);
    expect(t.takeException(),isNull);
  });
  testWidgets('P31 failed save rolls all generated changes back',(t)async{
    final f=electricalLabFixture();
    final before=f.toJson();
    await start(t,f,()async{throw StateError('write');});
    await tap(t,'electrical-direct-route');
    await tap(t,'plan-generate');
    await tap(t,'generate-confirm');
    await tap(t,'generate-save');
    expect(f.toJson(),before);
    expect(find.text('Изменения не сохранены.'),findsOneWidget);
    expect(t.takeException(),isNull);
  });
}

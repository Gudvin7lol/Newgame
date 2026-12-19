import 'package:zamer_app/models/electrical_design_draft.dart';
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
import 'package:zamer_app/services/electrical_auto_groups.dart';
import 'package:zamer_app/services/electrical_panel_catalog.dart';
import 'package:zamer_app/services/electrical_din_layout.dart';
import 'package:zamer_app/services/electrical_trace.dart';
import 'package:zamer_app/widgets/electrical_interactive.dart';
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
  testWidgets('P36 assign master and operate its single rocker',(t)async{
    final f=electricalLabFixture();
    connect(f,'l1',[key(f,'s1')]);
    await start(t,f,()async{});
    await tapPoint(t,f,'s2');
    await press(t,'master-setup');
    await press(t,'master-save');
    await press(t,'master-test');
    await press(t,'master-key');
    expect(paint(t).previewLightIds,contains('l1'));
    await press(t,'master-key');
    expect(paint(t).previewLightIds,isEmpty);
    expect(t.takeException(),isNull);
  });
  testWidgets('P36 signal preview, commit and isolate layers on plan',(t)async{
    final f=electricalLabFixture();
    await start(t,f,()async{});
    await press(t,'electrical-direct-route');
    await press(t,'plan-signal');
    await t.tapAt(t.getTopLeft(plan)+paint(t).origin+const Offset(2250,2550)*paint(t).scale);
    await t.pumpAndSettle();
    expect(f.electricalNetwork,isNull);
    expect(paint(t).signalOnly,isTrue);
    await press(t,'signal-save');
    expect(f.electricalNetwork!.routes3d.length,2);
    await press(t,'signal-layer');
    expect(paint(t).signalOnly,isFalse);
    await press(t,'signal-layer');
    expect(paint(t).signalOnly,isNull);
    expect(t.takeException(),isNull);
  });
  test('P33 selected junction auto-connects intermediate and both two-way switches once',(){
    final f=wired();
    final net=f.electricalNetwork!;
    expect(()=>ElectricalGeneration.forBox(f,net,box:net.terminals.first.junctionPointId,
      sourcePanel:'panel',line:net.circuits.single.generatedLineId!),throwsFormatException);
    final trace=CableTrace(f,'s3');
    expect(trace.circuits,{net.circuits.single.id});
    expect(trace.cables.length,5);
    expect(trace.current(null)!.toPointId,'s3');
    expect(CableTrace.leg(const ElectricalRouteVertex(xMm:0,yMm:0,zMm:2100),
      const ElectricalRouteVertex(xMm:0,yMm:0,zMm:900)),'↓ 1200 мм');
  });
  testWidgets('P33 circuit, measurements and visibility on phone',(t)async{
    final f=wired();
    await start(t,f,()async{});
    await tapPoint(t,f,'l1');
    expect(paint(t).litCircuits,isNotEmpty);
    await press(t,'route-measure');
    expect(paint(t).measureCableId,isNotNull);
    await press(t,'quick-routes');
    expect(paint(t).show3dRoutes,isFalse);
    await press(t,'quick-routes');
    expect(paint(t).show3dRoutes,isTrue);
    expect(t.takeException(),isNull);
  });
  testWidgets('P33 lower panel actuates actual keys without persisting test state',(t)async{
    final f=chain();
    await start(t,f,()async{fail('unexpected save');});
    await press(t,'electrical-light-preview');
    await press(t,'rocker-gl1-s1-1');
    expect(paint(t).previewLightIds,contains('l1'));
    expect(find.byKey(const ValueKey('peer-gl1-s3')),findsNothing);
    await tapPoint(t,f,'s3');
    expect(find.byKey(const ValueKey('light-preview-key-gl1')),findsOneWidget);
    expect(paint(t).previewLightIds,isEmpty);
    expect(t.takeException(),isNull);
  });
  testWidgets('P33 junction terminal diagram fits narrow phone',(t)async{
    final n=wired().electricalNetwork!;
    await t.pumpWidget(MaterialApp(home:Scaffold(body:SizedBox(width:306,child:SingleChildScrollView(
      child:BoxTrace(cables:n.cables,terminals:n.terminals,name:(c)=>c.description))))));
    await press(t,'box-contact-${n.terminals.first.id}');
    expect(find.text('Показать все соединения'),findsOneWidget);
    expect(t.takeException(),isNull);
  });
  testWidgets('P33 missing input report leaves board untouched',(t)async{
    final f=electricalLabFixture();
    await start(t,f,()async{fail('unexpected save');});
    for(final id in ['electrical-view-board','panel-catalog','panel-auto-fill']){
      await t.ensureVisible(find.byKey(ValueKey(id)));
      await t.pumpAndSettle();
      await press(t,id);
    }
    expect(find.textContaining('Подобрано 0 из'),findsWidgets);
    expect(f.electricalDesignDraft,isNull);
    expect(t.takeException(),isNull);
  });
  test('P33 batch selection only fills supported gaps and preserves manual ratings',(){
    final input=productOf('A9F74232')!, breaker=productOf('A9F74116')!;
    final f=electricalLabFixture();
    final data=(ElectricalAutoGroups(f)..setEstimates(true)).design;
    for(final id in data.consumers.keys.toList()){
      final c=data.consumers[id]!;
      data.consumers[id]=ElectricalConsumerDraft.fromJson({
        ...c.toJson(),'installedWatts':id=='r1'?2600:20,'demandFactor':1,'estimated':false,'isWetZone':false,
      });
    }
    f.electricalDesignDraft=data;
    final e=PanelEditor(ElectricalDinLayout(f));
    e.choose(-1,input);
    final i=e.plan.lines.indexWhere((l)=>l.pointIds.contains('r1'));
    e.setData(i,iz:18,fault:5);
    expect(e.fillMissing().first,contains('Подобрано 1 из'));
    expect(railProduct(e.d,i),breaker);
    expect(e.fillMissing().first,contains('Подобрано 0 из'));
    expect(railProduct(e.d,i),breaker);
    expect(f.electricalDesignDraft!.din,isNull);
  });
}
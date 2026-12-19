import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_network.dart';
import 'package:zamer_app/models/electrical_design_draft.dart';
import 'package:zamer_app/services/electrical_plan_tools.dart';
import 'package:zamer_app/services/electrical_schemes.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';

void main(){
  ElectricalLineManualDraft group(PanelPlan p,int i,{double rated=40})=>ElectricalLineManualDraft(
    lineId:p.lines[i].id,protection:ElectricalProtection.groupRcd,rcdId:'VD1',
    rcdRatedAmps:rated,rcdLeakageMa:30,rcdType:'A',curve:'C',breakerAmps:16,
    adjustedAmpacityAmps:12,cableSectionMm2:2.5,poles:'1P',breakingKa:6);

  test('P30 two circuits share one RCD, conflict check and cable warnings survive reload',(){
    final f=electricalLabFixture();
    final a=PanelPlan(f);
    final b=PanelPlan(a.update(0,group(a,0)));
    expect(f.electricalDesignDraft,isNull);
    expect(()=>b.update(1,group(b,1,rated:25)),throwsFormatException);
    final next=PanelPlan(FloorPlan.fromJson(b.update(1,group(b,1)).toJson()));
    expect(next.branches['rcd:VD1'],[0,1]);
    expect(next.label(0),'C16 А');
    final changed=PanelPlan(next.update(0,group(next,0,rated:63),updateShared:true));
    expect(changed.device(1)!.rcdRatedAmps,63);
    expect(changed.device(1)!.breakerAmps,16);
    expect(next.device(1)!.rcdRatedAmps,40);
    expect(next.result.issues.any((i)=>i.code=='ERR_CABLE_OVERLOAD'),isTrue);
    expect(next.device(1)!.breakingKa,6);
    expect(PanelPlan(next.update(0,null)).shared(0),isNull);
    next.floor.name='Changed';
    expect(()=>next.update(0,null),throwsFormatException);
  });

  FloorPlan withBox(){
    final f=electricalLabFixture();
    f.electricalPoints.add(PlanTools.boxes(f).first);
    return f;
  }
  ElectricalNetwork branch(FloorPlan f,ElectricalNetwork net) {
    final p=PanelPlan(f);
    return JunctionBranch.create(f,net,box:f.electricalPoints.last.id,panel:'panel',
      cores:3,line:p.lines.first,title:p.title(0),id:'g');
  }
  test('P30 branch geometry has no automatic splices or guessed roles',(){
    final f=withBox();
    final n=branch(f,ElectricalNetwork());
    expect(n.terminals,isEmpty);
    expect(n.cables.length,PanelPlan(f).lines.first.pointIds.length+1);
    expect(n.routes3d.length,n.cables.length);
    expect(n.cables.expand((c)=>c.cores).every((r)=>r.purpose==ElectricalCorePurpose.unspecified),isTrue);
    expect(()=>branch(f,n),throwsFormatException);
    expect(f.electricalNetwork,isNull);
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
  Future<void> pick(WidgetTester t,ElectricalPoint p) async {
    await t.tapAt(t.getTopLeft(canvas)+painter(t).marker(p));
    await t.pumpAndSettle();
  }

  testWidgets('P30 board line opens editable nameplate on phone',(t) async {
    final f=electricalLabFixture();
    await start(t,f,() async {});
    await tap(t,'electrical-view-board');
    await tap(t,'electrical-board-tab-wiring');
    expect(find.text('Однолинейная схема'),findsOneWidget);
    await tap(t,'scheme-line-0');
    await tap(t,'mode-rcbo');
    await t.enterText(find.byKey(const ValueKey('device-amp')),'10');
    await t.enterText(find.byKey(const ValueKey('device-ma')),'30');
    await tap(t,'device-save');
    final d=PanelPlan(f).device(0)!;
    expect(d.breakerAmps,10);
    expect(d.protection,ElectricalProtection.rcbo);
    expect(d.rcdLeakageMa,30);
    expect(t.takeException(),isNull);
  });

  testWidgets('P30 shared RCD is one tap target above its two lines',(t) async {
    final a=PanelPlan(electricalLabFixture());
    final b=PanelPlan(a.update(0,group(a,0)));
    final f=b.update(1,group(b,1));
    await start(t,f,() async {});
    await tap(t,'electrical-view-board');
    await tap(t,'electrical-board-tab-wiring');
    expect(find.byKey(const ValueKey('scheme-rcd-VD1')),findsOneWidget);
    expect(find.text('Групп под УЗО · 2'),findsOneWidget);
    await tap(t,'scheme-rcd-VD1');
    expect(find.textContaining('Обновить УЗО'),findsOneWidget);
    expect(t.takeException(),isNull);
  });

  testWidgets('P30 connect two free ends in box, save then undo',(t) async {
    final f=withBox();
    f.electricalNetwork=branch(f,ElectricalNetwork());
    await start(t,f,() async {});
    await pick(t,f.electricalPoints.last);
    await tap(t,'box-diagram');
    await tap(t,'pin-g-0/1');
    await tap(t,'pin-g-1/1');
    await tap(t,'box-connect-selected');
    expect(f.electricalNetwork!.terminals,isEmpty);
    expect(find.textContaining('X1 · 2'),findsOneWidget);
    await tap(t,'junction-save');
    expect(f.electricalNetwork!.terminals.single.members.length,2);
    await t.tap(find.byTooltip('Назад'));
    await t.pumpAndSettle();
    expect(f.electricalNetwork!.terminals,isEmpty);
    expect(t.takeException(),isNull);
  });
}

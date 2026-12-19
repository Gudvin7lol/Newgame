import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_schemes.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/services/electrical_light_control_service.dart';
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
  Finder by(String id)=>find.byKey(ValueKey(id));
  Future<void> tap(WidgetTester t,String id) async {
    await t.ensureVisible(by(id));
    await t.pumpAndSettle();
    await t.tap(by(id));
    await t.pumpAndSettle();
  }
  testWidgets('P34 filter preserves numbering, locate highlights group and lets user step through loads',(t)async{
    final f=electricalLabFixture(), p=PanelPlan(f);
    final i=p.lines.indexWhere((l)=>l.pointIds.contains('r4'));
    final ids=p.lines[i].pointIds;
    await start(t,f,()async{fail('navigation saved project');});
    await tap(t,'electrical-load-inventory');
    await tap(t,'load-filter-2');
    await tap(t,'load-search');
    await t.enterText(by('load-query'),'У кровати');
    await t.pumpAndSettle();
    expect(by('load-line-$i'),findsOneWidget);
    await tap(t,'load-line-$i');
    await tap(t,'load-locate-r4');
    expect(paint(t).selectedPointId,'r4');
    expect(paint(t).batchSelectedIds,ids.toSet());
    if(ids.length>1){
      await tap(t,'line-next');
      expect(paint(t).selectedPointId,ids[(ids.indexOf('r4')+1)%ids.length]);
    }
    await tap(t,'line-return');
    expect(by('electrical-loads-workspace'),findsOneWidget);
    expect(t.takeException(),isNull);
  });
  testWidgets('P34 load changes persist as one edit and update point watts',(t)async{
    final f=electricalLabFixture();
    var saves=0;
    await start(t,f,()async{saves++;});
    final i=PanelPlan(f).lines.indexWhere((l)=>l.pointIds.contains('l1'));
    await tap(t,'electrical-load-inventory');
    await tap(t,'load-line-$i');
    await tap(t,'load-edit-l1');
    await t.enterText(by('electrical-consumer-watts'),'120');
    await t.enterText(by('electrical-consumer-demand'),'0,5');
    await t.pumpAndSettle();
    expect(find.text('60,0 Вт'),findsOneWidget);
    await t.scrollUntilVisible(by('electrical-consumer-save'),180,
      scrollable:find.descendant(of:find.byType(BottomSheet),matching:find.byType(Scrollable)).first);
    await tap(t,'electrical-consumer-save');
    expect(saves,1);
    expect(f.electricalPoints.firstWhere((p)=>p.id=='l1').powerW,120);
    expect(f.electricalDesignDraft!.consumers['l1']!.calculatedWatts,60);
    expect(t.takeException(),isNull);
  });
  testWidgets('P34 glow fades on a separate layer and switching does not persist',(t)async{
    final f=electricalLabFixture();
    final ref=ElectricalLightControlService.options(f.electricalPoints.firstWhere((p)=>p.id=='s1')).first.ref;
    f.lightGroups.add(ElectricalLightGroup(id:'demo',name:'Кухня',pointId:ref.pointId,
      mechanismId:ref.mechanismId,channel:ref.channel,lightIds:['l1']));
    await start(t,f,()async{fail('unexpected save');});
    await tap(t,'electrical-light-preview');
    expect(by('glow-l1'),findsNothing);
    await tap(t,'rocker-demo-s1-1');
    expect(by('glow-l1'),findsOneWidget);
    expect(by('glow-l2'),findsNothing);
    await tap(t,'light-preview-key-demo');
    expect(by('glow-l1'),findsNothing);
    expect(t.takeException(),isNull);
  });
  testWidgets('P34 DIN group opens selected points without changing design',(t)async{
    final f=electricalLabFixture();
    await start(t,f,()async{fail('unexpected save');});
    await tap(t,'electrical-view-board');
    await tap(t,'cashmere-board-group-0');
    await tap(t,'din-locate');
    expect(paint(t).selectedPointId,PanelPlan(f).lines.first.pointIds.first);
    expect(by('line-return'),findsOneWidget);
    expect(t.takeException(),isNull);
  });
}

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_design_draft.dart';
import 'package:zamer_app/services/electrical_schemes.dart';
import 'package:zamer_app/services/electrical_job.dart';
import 'package:zamer_app/services/electrical_report.dart';
import 'package:zamer_app/services/electrical_generation.dart';
import 'package:zamer_app/services/estimate_service.dart';
import 'package:zamer_app/services/budget_service.dart';
import 'package:zamer_app/widgets/electrical_rack.dart';

FloorPlan example(){
  final f=electricalLabFixture();
  final g=ElectricalGeneration(f,automatic:true)..confirmed=true;
  return g.apply(f);
}
void main(){
  test('P38 one preview packs DIN and preserves manual physical routes',(){
    final f=example();
    expect(f.electricalDesignDraft?.din,isNotNull);
    expect(f.lightGroups,isNotEmpty);
    final net=f.electricalNetwork!;
    net.cables.first.explicitReserveMm=730;
    final before=jsonEncode(f.toJson());
    final g=ElectricalGeneration(f,automatic:true);
    expect(g.preview.electricalNetwork!.toJson(),net.toJson());
    expect(jsonEncode(f.toJson()),before);
  });
  test('P39 isolation and movement never edit live state',(){
    final f=example();
    final before=jsonEncode(f.toJson());
    final s=RackSession(f)..toggle(0);
    expect(s.cut,containsAll(s.din.lines.first.pointIds));
    expect(s.cut.intersection(s.live),isEmpty);
    s.toggle(0);
    expect(s.cut,isEmpty);
    s.move(0,0,-1);
    expect(s.issue,isNotNull);
    expect(jsonEncode(f.toJson()),before);
  });
  test('P39 tapping a load selects its branch without cutting it; shared RCD isolates both',(){
    final f=electricalLabFixture();
    ElectricalLineManualDraft group(PanelPlan p,int i)=>ElectricalLineManualDraft(
      lineId:p.lines[i].id,protection:ElectricalProtection.groupRcd,rcdId:'VD1',
      rcdRatedAmps:40,rcdLeakageMa:30,rcdType:'A',curve:'C',breakerAmps:16,
      adjustedAmpacityAmps:18,cableSectionMm2:2.5,poles:'1P',breakingKa:6);
    final a=PanelPlan(f);
    final b=PanelPlan(a.update(0,group(a,0)));
    final s=RackSession(b.update(1,group(b,1)));
    s.locate(s.din.lines[1].pointIds.first);
    expect(s.selected,1);
    expect(s.cut,isEmpty);
    s.toggle(-3-s.din.heads.indexWhere((h)=>h.name=='VD1'));
    expect(s.affected,{0,1});
    expect(s.active(0),isFalse);
    expect(s.active(1),isFalse);
  });
  test('P40 completed cable expires after endpoint or cable changes',(){
    final f=example();
    final job=ElectricalJob(f)..mark(true);
    final copy=job.apply();
    expect(ElectricalJob(copy).completed,1);
    copy.electricalNetwork!.cables.first.cableSpec='other';
    expect(ElectricalJob(copy).completed,0);
    expect(ElectricalJob(f).completed,0);
  });
  test('P41 prices enter plan once and never actual expenditure',(){
    final j=ElectricalJob(example());
    j.design.includeEstimate=true;
    j.design.electricalPrices['Монтаж электроточек|шт.']=100;
    j.design.electricalPrices['Коробка распределительная|шт.']=210;
    final project=MeasureProject(id:'p',name:'P',floors:[j.apply()]);
    final b=BudgetService.review(project);
    expect(b.actualTotal,0);
    expect(b.plannedLabor,j.sum(true));
    expect(b.plannedMaterials,j.sum(false));
    expect(b.plannedMaterials,greaterThan(0));
    expect(EstimateService.buildWork(project).lines.where((e)=>e.name=='Монтаж электроточек').length,1);
  });
  testWidgets('P41 offline PDF renders Cyrillic layout and schedule',(t)async{
    final bytes=await t.runAsync(()=>electricalReport(ElectricalJob(example())));
    expect(ascii.decode(bytes!.take(4).toList()),'%PDF');
  });
  testWidgets('P42 phone preview, progress save, live breaker simulation',(t)async{
    t.view.physicalSize=const Size(360,780);
    t.view.devicePixelRatio=1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final f=electricalLabFixture();
    var saves=0;
    await t.pumpWidget(ElectricalLabApp(floor:f,onChanged:()async{saves++;}));
    await t.pumpAndSettle();
    Future<void> tap(String id)async{
      final k=find.byKey(ValueKey(id));
      await t.ensureVisible(k);await t.pumpAndSettle();
      await t.tap(k);await t.pumpAndSettle();
    }
    await tap('auto-project');
    await tap('generate-confirm');
    await tap('generate-save');
    await tap('job-install');
    await tap('job-mark');
    await tap('job-next');
    await tap('job-tab-1');
    await tap('job-save');
    expect(ElectricalJob(f).completed,1);
    await tap('electrical-view-board');
    await tap('test-rack');
    await tap('lever-0');
    expect(find.byIcon(Icons.power_off),findsWidgets);
    expect(find.byKey(const ValueKey('supply-path-0')),findsOneWidget);
    expect(saves,2);
    expect(t.takeException(),isNull);
  });
}
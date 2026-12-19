import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_schemes.dart';
import 'package:zamer_app/models/electrical_design_draft.dart';
import 'package:zamer_app/services/electrical_auto_groups.dart';
import 'package:zamer_app/services/electrical_din_layout.dart';
import 'package:zamer_app/services/electrical_panel_catalog.dart';

void main(){
  final input=productOf('A9F74232')!, breaker=productOf('A9F74116')!,
      rcd=productOf('A9R21240')!, diff=productOf('UI-VD10-1-016-C-030-A-2')!;
  test('P32 shared RCD, input, reserve and pins are counted once and survive reload',(){
    final f=electricalLabFixture();
    final d=ElectricalDinLayout(f);
    d.change(0,width:1,model:'',pin:(row:0,slot:0));
    final e=PanelEditor(d);
    e.choose(-1,input);
    e.choose(0,breaker);
    e.choose(0,rcd);
    e.choose(1,rcd,group:'VD1');
    expect(e.plan.branches['rcd:VD1'],[0,1]);
    expect(d.heads.length,2);
    expect(d.used,d.lines.length+4);
    expect(d.slots.first[0],0);
    expect(railProduct(d,-3),input);
    expect(railProduct(d,0),breaker);
    expect(railProduct(d,-4),rcd);
    expect(()=>d.move(1,0,1),throwsFormatException);
    d.cabinet.reservePercent=30;
    d.resize(rows:0,columns:6,reserved:0);
    expect(d.spare*100,greaterThanOrEqualTo(d.capacity*30));
    expect(f.electricalDesignDraft,isNull);
    f.electricalDesignDraft=d.apply();
    final after=ElectricalDinLayout(FloorPlan.fromJson(f.toJson()));
    expect(after.cabinet.reservePercent,30);
    expect(after.slots,d.slots);
    expect(after.heads,d.heads);
    final next=PanelEditor(after);
    next.choose(1,diff);
    expect(after.heads.length,2);
    expect(after.width(1),2);
    next.choose(0,diff);
    expect(after.heads.length,1);
    expect(after.cabinet.rcdSkus,isEmpty);
    expect(after.device(0)!.rcdId,isNull);
    expect(PanelPlan(f).shared(0),'VD1');
    expect(after.apply().din!.rcdSkus,isEmpty);
    after.floor.name='Changed';
    expect(after.apply,throwsFormatException);
  });

  test('P32 manual limits, fault current and estimates restrict catalog matches',(){
    expect(panelCatalog.map((p)=>p.sku).toSet().length,20);
    final f=electricalLabFixture();
    f.electricalDesignDraft=(ElectricalAutoGroups(f)..setEstimates(true)).design;
    final e=PanelEditor(ElectricalDinLayout(f));
    expect(e.candidates(-1,PanelRole.input,null),isEmpty);
    e.choose(-1,input);
    final i=e.plan.lines.indexWhere((l)=>l.pointIds.contains('r1'));
    e.setData(i,iz:12,fault:5);
    expect(e.candidates(-1,PanelRole.input,null),[input]);
    expect(e.block(i,breaker),isNotNull);
    e.setData(i,iz:20,fault:5);
    expect(e.block(i,productOf('UI-VA20-1-016-C')!),isNotNull);
    expect(e.candidates(i,PanelRole.breaker,null),isEmpty);
    expect(e.block(i,breaker),isNull);
    expect(e.block(i,productOf('UI-DV21-2-025-030')!),isNotNull);
    expect(()=>e.choose(i,productOf('UI-VA20-1-016-C')!),throwsFormatException);
    expect(e.plan.result.approvedForInstallation,isFalse);
  });

  test('P32 documented load bounds the shortlist from below, cable and kA from above',(){
    final f=electricalLabFixture();
    final data=(ElectricalAutoGroups(f)..setEstimates(true)).design;
    for(final id in data.consumers.keys.toList()){
      final c=data.consumers[id]!;
      data.consumers[id]=ElectricalConsumerDraft.fromJson({
        ...c.toJson(),'installedWatts':id=='r1'?2600:20,'demandFactor':1,'estimated':false,
      });
    }
    f.electricalDesignDraft=data;
    final e=PanelEditor(ElectricalDinLayout(f));
    e.choose(-1,input);
    final i=e.plan.lines.indexWhere((l)=>l.pointIds.contains('r1'));
    e.setData(i,iz:18,fault:5);
    expect(e.candidates(i,PanelRole.breaker,null),[breaker]);
    expect(e.candidates(i,PanelRole.rcbo,null),[diff]);
    e.setData(i,iz:12,fault:5);
    expect(e.candidates(i,PanelRole.breaker,null),isEmpty);
    expect(e.candidates(i,PanelRole.rcbo,null),isEmpty);
  });

  test('P32 fixed cabinet preserves reserved percentage or reports a deficit',(){
    final d=ElectricalDinLayout(electricalLabFixture());
    final e=PanelEditor(d);
    e.choose(-1,input);
    d.cabinet.reservePercent=30;
    d.resize(rows:1,columns:12,reserved:0);
    expect(d.complete,isFalse);
    d.resize(rows:0,columns:12,reserved:0);
    expect(d.complete,isTrue);
    expect(d.rows,greaterThan(1));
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


  testWidgets('P32 pick and save a catalog device on phone',(t) async {
    final f=electricalLabFixture();
    var saves=0;
    await start(t,f,() async {saves++;});
    await tap(t,'electrical-view-board');
    await tap(t,'panel-catalog');
    await tap(t,'sku-A9F74232');
    expect(f.electricalDesignDraft,isNull);
    await tap(t,'panel-save');
    expect(saves,1);
    expect(f.electricalDesignDraft!.din!.inputSku,'A9F74232');
    expect(f.electricalDesignDraft!.settings.inputBreakerAmps,32);
    expect(t.takeException(),isNull);
  });
}

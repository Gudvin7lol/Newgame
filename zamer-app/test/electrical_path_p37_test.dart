import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_network.dart';
import 'package:zamer_app/models/electrical_design_draft.dart';
import 'package:zamer_app/services/electrical_plan_tools.dart';
import 'package:zamer_app/services/electrical_schemes.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';

import 'package:zamer_app/widgets/electrical_interactive.dart';
import 'package:zamer_app/widgets/electrical_schemes.dart';
import 'package:zamer_app/services/electrical_generation.dart';
import 'electrical_bend_p35_test.dart' show key,point,connect;
void main(){
  ElectricalLineManualDraft group(PanelPlan p,int i,{double rated=40})=>ElectricalLineManualDraft(
    lineId:p.lines[i].id,protection:ElectricalProtection.groupRcd,rcdId:'VD1',
    rcdRatedAmps:rated,rcdLeakageMa:30,rcdType:'A',curve:'C',breakerAmps:16,
    adjustedAmpacityAmps:12,cableSectionMm2:2.5,poles:'1P',breakingKa:6);
  Future<void> tap(WidgetTester t,String id)async{
    final k=find.byKey(ValueKey(id));
    await t.ensureVisible(k);
    await t.pumpAndSettle();
    await t.tap(k);
    await t.pumpAndSettle();
  }
  Widget narrow(Widget child)=>MaterialApp(home:Scaffold(body:SizedBox(width:306,
    child:SingleChildScrollView(child:child))));
  testWidgets('P37 shared device stays visible while sibling circuits are isolated',(t)async{
    final a=PanelPlan(electricalLabFixture());
    final b=PanelPlan(a.update(0,group(a,0)));
    final p=PanelPlan(b.update(1,group(b,1)));
    String? picked;
    await t.pumpWidget(narrow(BoardDiagram(data:p,supply:(){},edit:(_){},locate:(i,id)=>picked=id)));
    await tap(t,'path-select-0');
    expect(find.text('Общее УЗО · VD1'),findsOneWidget);
    expect(find.byKey(const ValueKey('scheme-line-1')),findsNothing);
    final id=p.lines.first.pointIds.first;
    await tap(t,'path-point-$id');
    expect(picked,id);
    await tap(t,'path-all');
    expect(find.byKey(const ValueKey('scheme-line-1')),findsOneWidget);
    expect(t.takeException(),isNull);
  });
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
  testWidgets('P37 terminal reveals exactly the connected conductors, navigate and reset',(t)async{
    final n=wired().electricalNetwork!;
    await t.pumpWidget(narrow(BoxTrace(cables:n.cables,terminals:n.terminals,name:(c)=>c.toPointId)));
    final first=n.terminals.first;
    await tap(t,'box-contact-${first.id}');
    for(final r in first.members)expect(find.byKey(ValueKey('member-${r.key}')),findsOneWidget);
    await tap(t,'terminal-next');
    expect(find.byKey(ValueKey('terminal-${n.terminals[1].id}')),findsOneWidget);
    for(final r in first.members)expect(find.byKey(ValueKey('member-${r.key}')),findsNothing);
    await tap(t,'terminal-prev');
    await tap(t,'terminal-reset');
    expect(find.byKey(ValueKey('box-contact-${first.id}')),findsOneWidget);
    expect(t.takeException(),isNull);
  });
}
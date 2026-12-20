import 'package:zamer_app/services/electrical_din_layout.dart';
import 'package:zamer_app/widgets/electrical_assembly.dart';
import 'electrical_automation_p42_test.dart' show example;
import 'dart:io';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_network.dart';
import 'package:zamer_app/models/electrical_design_draft.dart';
import 'package:zamer_app/services/electrical_plan_tools.dart';
import 'package:zamer_app/services/electrical_schemes.dart';

import 'package:zamer_app/widgets/electrical_interactive.dart';
import 'package:zamer_app/widgets/electrical_schemes.dart';
import 'package:zamer_app/services/electrical_generation.dart';
import 'electrical_bend_p35_test.dart' show key,point,connect;
void main(){
  ElectricalLineManualDraft group(PanelPlan p,int i,{double rated=40})=>ElectricalLineManualDraft(
    lineId:p.lines[i].id,protection:ElectricalProtection.groupRcd,rcdId:'VD1',
    rcdRatedAmps:rated,rcdLeakageMa:30,rcdType:'A',curve:'C',breakerAmps:16,
    adjustedAmpacityAmps:18,cableSectionMm2:2.5,poles:'1P',breakingKa:6);
  Future<void> tap(WidgetTester t,String id)async{
    final k=find.byKey(ValueKey(id));
    await t.ensureVisible(k);
    await t.pumpAndSettle();
    await t.tap(k);
    await t.pumpAndSettle();
  }
  Widget narrow(Widget child)=>MaterialApp(home:Scaffold(body:SizedBox(width:306,
    child:SingleChildScrollView(child:child))));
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
  PanelPlan board(){
    final a=PanelPlan(electricalLabFixture());
    final b=PanelPlan(a.update(0,group(a,0)));
    return PanelPlan(b.update(1,group(b,1)));
  }
  PanelPlan masterPlan(){
    final f=example(),group=f.lightGroups.first;
    f.electricalPoints.add(ElectricalPoint(id:'master',type:ElectricalPointType.switchPoint,xMm:10,yMm:10,label:'Прихожая'));
    f.electricalDesignDraft!.masters['master']=[group.id];
    return PanelPlan(f);
  }
  Widget layout(PanelPlan p)=>BoardDiagram(data:p,din:ElectricalDinLayout(p.floor),supply:(){},edit:(_){});
  Widget box(ElectricalNetwork n)=>BoxTrace(cables:n.cables,terminals:n.terminals,
      name:(c)=>const {'l1':'Светильник','s1':'У входа','s2':'У окна','s3':'У кровати'}[c.toPointId]??'Щит');
  testWidgets('P45 select shared DIN head and follow one of its lines',(t)async{
    final p=board(),d=ElectricalDinLayout(p.floor);
    final pos=d.headPlaces[d.heads.indexWhere((h)=>h.name=='VD1')]!;
    await t.pumpWidget(narrow(layout(p)));
    await tap(t,'cabinet-switch');
    await tap(t,'cab-${pos.row}-${pos.slot}');
    expect(find.byKey(const ValueKey('cab-line-1')),findsOneWidget);
    await tap(t,'cab-line-0');
    expect(find.byKey(ValueKey('supply-strip-${p.lines.first.id}')),findsOneWidget);
    expect(t.takeException(),isNull);
  });
  testWidgets('P45 contactor preview is reversible and does not change the layout',(t)async{
    final p=masterPlan(),d=ElectricalDinLayout(p.floor);
    final original=d.slots.toString();
    await t.pumpWidget(narrow(CabinetView(p,d,open:(_){},supply:(){})));
    await tap(t,'km-master-2');
    expect(find.byKey(const ValueKey('fit-master')),findsOneWidget);
    expect(d.slots.toString(),original);
    await tap(t,'km-master-2');
    expect(find.byKey(const ValueKey('fit-master')),findsNothing);
    expect(t.takeException(),isNull);
  });
  testWidgets('P45 A and B pairs are navigable and incomplete pairs are flagged',(t)async{
    final n=wired().electricalNetwork!;
    final a=n.terminals.firstWhere((e)=>e.mark.endsWith('T1.1A'));
    final b=n.terminals.firstWhere((e)=>e.mark.endsWith('T1.1B'));
    await t.pumpWidget(narrow(box(n)));
    await tap(t,'traveller-view');
    expect(find.byKey(ValueKey('pair-${a.id}')),findsOneWidget);
    await tap(t,'pair-${b.id}');
    expect(find.byKey(ValueKey('terminal-${b.id}')),findsOneWidget);
    await tap(t,'terminal-reset');
    n.terminals.remove(b);
    await t.pumpWidget(narrow(box(n)));
    await t.pumpAndSettle();
    expect(find.text('Проверь пары жил A и B'),findsOneWidget);
    expect(t.takeException(),isNull);
  });
  testWidgets('P47 pick adjacent connector, isolate and reset',(t)async{
    final n=wired().electricalNetwork!;
    await t.pumpWidget(narrow(box(n)));
    await tap(t,'connector-${n.terminals.first.id}');
    await tap(t,'connector-${n.terminals[1].id}');
    expect(find.byKey(ValueKey('terminal-${n.terminals[1].id}')),findsOneWidget);
    await tap(t,'isolate-contact');
    expect(find.byKey(ValueKey('connector-${n.terminals.first.id}')),findsNothing);
    await tap(t,'terminal-reset');
    expect(find.byKey(ValueKey('connector-${n.terminals.first.id}')),findsOneWidget);
    expect(t.takeException(),isNull);
  });
  testWidgets('P47 open a linked junction from rail',(t)async{
    final p=masterPlan(),d=ElectricalDinLayout(p.floor);
    final circuit=p.floor.electricalNetwork!.circuits.firstWhere((e)=>e.generatedLineId!=null);
    final i=p.lines.indexWhere((e)=>e.id==circuit.generatedLineId);
    final pos=d.places[i]!;
    ElectricalPoint? selected;
    await t.pumpWidget(narrow(BoardDiagram(data:p,din:d,supply:(){},edit:(_){},openBox:(b)=>selected=b)));
    await tap(t,'cabinet-switch');
    await tap(t,'cab-${pos.row}-${pos.slot}');
    final target=find.byWidgetPredicate((w)=>w.key is ValueKey<String>&&(w.key as ValueKey<String>).value.startsWith('cab-box-')).first;
    await t.ensureVisible(target);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
    expect(selected?.type,ElectricalPointType.junctionBox);
  });
  if(Platform.environment['ELECTRIC_SHOTS']=='true')testWidgets('P45 phone previews',(t)async{
    t.view.physicalSize=const Size(360,820);
    t.view.devicePixelRatio=1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.runAsync(()async{
      final root=Platform.environment['FLUTTER_ROOT'];
      final icons=File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
      if(await icons.exists()){
        final loader=FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(await icons.readAsBytes())));
        await loader.load();
      }
      final file=File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
      if(await file.exists()){
        final loader=FontLoader('DejaVu')..addFont(Future.value(ByteData.sublistView(await file.readAsBytes())));
        await loader.load();
      }
    });
    final k=GlobalKey();
    Future<void> show(String title,Widget child)async{
      await t.pumpWidget(RepaintBoundary(key:k,child:MaterialApp(
        debugShowCheckedModeBanner:false,theme:ThemeData(brightness:Brightness.dark,fontFamily:'DejaVu',colorSchemeSeed:const Color(0xffffcc96)),
        home:Scaffold(backgroundColor:const Color(0xff191715),appBar:AppBar(title:Text(title)),
        body:SingleChildScrollView(padding:const EdgeInsets.all(14),child:child)))));
      await t.pumpAndSettle();
    }
    Future<void> save(String name)async{
      expect(t.takeException(),isNull);
      await t.runAsync(()async{
        final b=k.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final img=await b.toImage(pixelRatio:2);
        final data=await img.toByteData(format:ui.ImageByteFormat.png);
        img.dispose();
        final dir=await Directory('build/electrical-preview').create(recursive:true);
        await File('${dir.path}/Zamer-P47-$name.png').writeAsBytes(data!.buffer.asUint8List());
      });
    }
    await show('Щит',layout(masterPlan()));
    await tap(t,'cabinet-switch');
    await tap(t,'km-master-2');
    expect(find.text('?'),findsNothing);
    expect(find.text('9–10'),findsOneWidget);
    expect(t.getRect(find.byKey(const ValueKey('cab-0-11'))).right,lessThanOrEqualTo(360));
    final demo=masterPlan(),d=ElectricalDinLayout(demo.floor);
    await t.pumpWidget(const SizedBox.shrink());
    await show('Щит',BoardDiagram(data:demo,din:d,supply:(){},edit:(_){},openBox:(_){}));
    await tap(t,'cabinet-switch');
    final slot=d.places[0]!;
    await tap(t,'cab-${slot.row}-${slot.slot}');
    await save('Board');
    final net=wired().electricalNetwork!;
    await show('Коробка  /  Освещение',box(net));
    await tap(t,'traveller-view');
    expect(find.text('У кровати'),findsOneWidget);
    expect(find.text('У входа'),findsOneWidget);
    expect(find.text('У окна'),findsOneWidget);
    await t.tap(find.text('Проходные выключатели'));
    await t.pumpAndSettle();
    await tap(t,'connector-${net.terminals[1].id}');
    await save('Box');
  });
}

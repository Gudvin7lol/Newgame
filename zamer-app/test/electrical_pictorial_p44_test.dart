import 'dart:io';
import 'dart:ui' as ui;
import 'dart:typed_data';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:zamer_app/widgets/electrical_pictorial.dart';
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
  testWidgets('P44 narrow panel selects supply or group settings',(t)async{
    final p=board();
    int picked=-1;
    await t.pumpWidget(narrow(BoardDiagram(data:p,startLine:p.lines.first.id,supply:()=>picked=42,edit:(i)=>picked=i)));
    await t.pumpAndSettle();
    expect(find.descendant(of:find.byType(SupplyStrip),matching:find.byType(ModuleFace)),findsNWidgets(3));
    for(final i in [0,1,2]){
      await tap(t,'supply-stage-$i');
      await tap(t,'supply-configure');
      expect(picked,i==0?42:0);
      picked=-1;
    }
    expect(t.takeException(),isNull);
  });
  testWidgets('P44 disconnected core is flagged and can be inspected',(t)async{
    await t.pumpWidget(narrow(const ContactBlock(tag:'X1',name:'Освещение',rows:[
      (id:'lost',title:'Кабель удалён',core:'Без жилы',note:'Проверь схему',color:Colors.red,found:false),
    ])));
    expect(find.textContaining('Отсутствует жила'),findsOneWidget);
    await tap(t,'member-lost');
    expect(find.textContaining('Проверь схему'),findsOneWidget);
    await tap(t,'member-lost');
    expect(find.textContaining('Проверь схему'),findsNothing);
    expect(t.takeException(),isNull);
  });
  if(Platform.environment['ELECTRIC_SHOTS']=='true')testWidgets('P44 phone previews',(t)async{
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
        await File('${dir.path}/Zamer-P44-$name.png').writeAsBytes(data!.buffer.asUint8List());
      });
    }
    final p=board();
    await show('Щит  /  Схема',BoardDiagram(data:p,startLine:p.lines.first.id,supply:(){},edit:(_){}));
    await tap(t,'supply-stage-1');
    await save('Board');
    final n=wired().electricalNetwork!;
    await show('Коробка  /  Освещение',BoxTrace(cables:n.cables,terminals:n.terminals,
      name:(c)=>const {'l1':'Светильник','s1':'У входа','s2':'У окна','s3':'У кровати'}[c.toPointId]??'Щит'));
    final first=n.terminals.first;
    await tap(t,'box-contact-${first.id}');
    await tap(t,'member-${first.members.first.key}');
    await save('Box');
  });
}

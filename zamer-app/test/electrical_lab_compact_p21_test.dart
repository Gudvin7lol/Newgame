import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/widgets/electrical_point_properties.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'electrical_frame_fan_p15_test.dart' show fixture;
import 'electrical_lab_batch_p20_test.dart' show socket;

void main(){
 testWidgets('P21.1.1 compact single switch properties and variant picker',(tester)async{
   tester.view.physicalSize=const Size(390,844);
   tester.view.devicePixelRatio=1;
   addTearDown(tester.view.resetPhysicalSize);
   addTearDown(tester.view.resetDevicePixelRatio);
   final f=fixture();
   final p=socket('sw',800,900)..type=ElectricalPointType.switchPoint;
   p.modules..clear()..add(ElectricalModuleType.switch1);
   f.electricalPoints.add(p);
   ElectricalPoint? saved;
   await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
     onPressed:()async{saved=await showModalBottomSheet<ElectricalPoint>(
       context:context,isScrollControlled:true,builder:(_)=>ElectricalPointProperties(
       point:p,circuits:const [],floor:f));},child:const Text('Открыть'))))));
   await tester.tap(find.text('Открыть'));await tester.pumpAndSettle();
   expect(find.byKey(const ValueKey('point-module-pitch')),findsNothing);
   await tester.tap(find.byKey(const ValueKey('electrical-variant-picker')));
   await tester.pumpAndSettle();
   final two=find.byKey(const ValueKey('electrical-variant-switch.two'));
   await tester.ensureVisible(two);await tester.tap(two);await tester.pumpAndSettle();
   await tester.tap(find.byKey(const ValueKey('point-save')));
   await tester.pumpAndSettle();
   expect(saved?.deviceCatalogId,'switch.two');
   expect(saved?.modules.single,ElectricalModuleType.switch2);
   expect(p.deviceCatalogId,isNull);
   expect(tester.takeException(),isNull);
 });
 testWidgets('P21.1.1 pinch out cannot shrink plan below relative minimum',(tester)async{
   tester.view.physicalSize=const Size(390,844);
   tester.view.devicePixelRatio=1;
   addTearDown(tester.view.resetPhysicalSize);
   addTearDown(tester.view.resetDevicePixelRatio);
   final f=fixture()..electricalPoints.add(socket('s',800,300));
   final before=f.toJson();
   await tester.pumpWidget(MaterialApp(home:Scaffold(body:ElectricalScreen(
     floor:f,labCompactUi:true,requestedMode:ElectricalMode.select,onChanged:()async{}))));
   await tester.pumpAndSettle();
   final plan=find.byWidgetPredicate((w)=>w is CustomPaint && w.painter is ElectricalPlanPainter);
   double scale()=>(tester.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter).scale;
   final fit=scale();
   final top=tester.getTopLeft(plan);
   final a=await tester.startGesture(top+const Offset(50,90),pointer:1);
   final b=await tester.startGesture(top+const Offset(250,90),pointer:2);
   await b.moveBy(const Offset(-170,0));await tester.pump();
   await a.up();await b.up();await tester.pumpAndSettle();
   expect(scale(),greaterThanOrEqualTo(fit*.85-.00001));
   expect(f.toJson(),before);
 });
}

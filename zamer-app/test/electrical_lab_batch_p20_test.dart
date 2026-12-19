import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_batch_edit.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'electrical_frame_fan_p15_test.dart' show fixture;

ElectricalPoint socket(String id,double u,double z)=>ElectricalPoint(
 id:id,type:ElectricalPointType.socket,xMm:u,yMm:0,wallId:'w1',
 wallOffsetMm:u,heightMm:z,wallSide:1);

void main(){
 test('P20.5 detached batch height and atomic conflict rejection',(){
   final f=fixture()..electricalPoints.addAll([socket('a1',700,300),socket('a2',1700,900)]);
   final before=f.toJson();
   final next=ElectricalBatchEdit.height(f,{'a1','a2'},450);
   expect(next.electricalPoints.map((p)=>p.heightMm),[450,450]);
   expect(f.toJson(),before);
   f.electricalPoints.add(socket('other',700,600));
   final snapshot=f.toJson();
   expect(()=>ElectricalBatchEdit.height(f,{'a1','a2'},600),throwsFormatException);
   expect(f.toJson(),snapshot);
 });
 testWidgets('P20.5 select two points, commit one height command, undo',(tester)async{
   tester.view.physicalSize=const Size(390,844);
   tester.view.devicePixelRatio=1;
   addTearDown(tester.view.resetPhysicalSize);
   addTearDown(tester.view.resetDevicePixelRatio);
   final f=fixture()..electricalPoints.addAll([socket('a1',700,300),socket('a2',1700,900)]);
   final before=f.toJson();
   var saves=0;
   await tester.pumpWidget(MaterialApp(home:Scaffold(body:ElectricalScreen(
     floor:f,labCompactUi:true,requestedMode:ElectricalMode.select,
     onChanged:()async{saves++;}))));
   await tester.pumpAndSettle();
   await tester.tap(find.byKey(const ValueKey('electrical-lab-multi')));
   await tester.pumpAndSettle();
   final plan=find.byWidgetPredicate((w)=>w is CustomPaint && w.painter is ElectricalPlanPainter);
   final p=tester.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter;
   await tester.tapAt(tester.getTopLeft(plan)+p.p(700,0));
   await tester.pumpAndSettle();
   await tester.tapAt(tester.getTopLeft(plan)+p.p(1700,0));
   await tester.pumpAndSettle();
   expect(find.text('Выбрано: 2'),findsOneWidget);
   await tester.tap(find.byKey(const ValueKey('electrical-lab-batch-height')));
   await tester.pumpAndSettle();
   await tester.enterText(find.byKey(const ValueKey('electrical-lab-batch-height-input')),'450');
   await tester.tap(find.byKey(const ValueKey('electrical-lab-batch-apply')));
   await tester.pumpAndSettle();
   expect(f.electricalPoints.map((p)=>p.heightMm),[450,450]);
   expect(saves,1);
   await tester.tap(find.byTooltip('Назад'));
   await tester.pumpAndSettle();
   expect(f.toJson(),before);
   expect(saves,2);
   expect(tester.takeException(),isNull);
 });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_light_control_service.dart';
import 'package:zamer_app/services/electrical_mechanism_edit.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';

void main(){
 test('P22.1 explicit light group creates identities only on saved clone and roundtrips',(){
   final f=electricalLabFixture();
   final before=f.toJson();
   final p=f.electricalPoints.firstWhere((p)=>p.id=='s1');
   final o=ElectricalLightControlService.options(p).single;
   final g=ElectricalLightGroup(id:'g',name:'Кухня',pointId:o.pointId,mechanismId:o.mechanismId,
      channel:o.channel,lightIds:['l1','l2']);
   final next=ElectricalLightControlService.put(f,g);
   expect(f.toJson(),before);
   expect(next.lightGroups.single.toJson(),g.toJson());
   expect(next.electricalPoints.firstWhere((p)=>p.id=='s1').mechanismRecords.single.id,o.mechanismId);
   expect(next.electricalNetwork,isNull);
   expect(FloorPlan.fromJson(next.toJson()).toJson(),next.toJson());
   final duplicate=ElectricalLightGroup(id:'g2',name:'Другая',pointId:o.pointId,mechanismId:o.mechanismId,
      channel:o.channel,lightIds:['l3']);
   expect(()=>ElectricalLightControlService.put(next,duplicate),throwsFormatException);
   expect(()=>ElectricalLightControlService.put(f,g.withLights(['r1'])),throwsFormatException);
   final replacement=ElectricalPoint.fromJson(next.electricalPoints.firstWhere((p)=>p.id=='s1').toJson());
   ElectricalMechanismEdit.replace(replacement,0,ElectricalModuleType.socket220);
   expect(ElectricalLightControlService.editProblem(next,replacement),isNotNull);
   expect(ElectricalLightControlService.pointInUse(next,'l1'),isTrue);
 });
 testWidgets('P22.1 choose controller then light on plan and save once',(tester)async{
   tester.view.physicalSize=const Size(390,844);
   tester.view.devicePixelRatio=1;
   addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
   final f=electricalLabFixture();var saves=0;
   await tester.pumpWidget(ElectricalLabApp(floor:f,onChanged:()async{saves++;}));
   await tester.pumpAndSettle();
   await tester.tap(find.byKey(const ValueKey('electrical-light-groups')));
   await tester.pumpAndSettle();
   final controller=find.byKey(const ValueKey('light-controller-s1-m1-1'));
   await tester.ensureVisible(controller);await tester.tap(controller);await tester.pumpAndSettle();
   final plan=find.byWidgetPredicate((w)=>w is CustomPaint&&w.painter is ElectricalPlanPainter);
   final paint=tester.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter;
   final lamp=f.electricalPoints.firstWhere((p)=>p.id=='l1');
   await tester.tapAt(tester.getTopLeft(plan)+paint.marker(lamp));await tester.pumpAndSettle();
   await tester.tap(find.byKey(const ValueKey('light-group-save')));await tester.pumpAndSettle();
   expect(f.lightGroups.single.lightIds,['l1']);expect(saves,1);
   expect(tester.takeException(),isNull);
 });
}

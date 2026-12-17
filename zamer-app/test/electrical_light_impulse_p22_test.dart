import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_light_control_service.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';

FloorPlan buttonFloor(){
  final f=electricalLabFixture();
  f.electricalPoints.firstWhere((p)=>p.id=='s1').deviceCatalogId='switch.button';
  f.electricalPoints.firstWhere((p)=>p.id=='s2').deviceCatalogId='switch.button';
  return f;
}
ElectricalLightControlRef ref(FloorPlan f,String id)=>ElectricalLightControlService.options(f.electricalPoints.firstWhere((p)=>p.id==id)).single.ref;
ElectricalLightGroup group(FloorPlan f)=>ElectricalLightGroup(id:'pulse',name:'Коридор',pointId:'s1',mechanismId:ref(f,'s1').mechanismId,channel:1,lightIds:['l1'],additionalControllers:[ref(f,'s2')],relayId:'relay-pulse');

void main(){
 test('P22.5 every button actuates the same relay, no project mutations',(){
   final f=buttonFloor();final before=f.toJson();
   final n=ElectricalLightControlService.put(f,group(f));
   expect(f.toJson(),before);
   final saved=n.lightGroups.single;
   expect(ElectricalLightControlService.isImpulse(n,saved),isTrue);
   expect(saved.relayId,'relay-pulse');
   expect(FloorPlan.fromJson(n.toJson()).toJson(),n.toJson());
   final snapshot=n.toJson();
   var active=ElectricalLightControlService.actuate(n,{},saved.id,saved.controllers.first);
   expect(ElectricalLightControlService.lightLevels(n,active,{}),{'l1':1.0});
   active=ElectricalLightControlService.actuate(n,active,saved.id,saved.controllers.last);
   expect(active,isEmpty);
   expect(n.toJson(),snapshot);
 });
 test('buttons need explicit relay; direct devices cannot join impulse group',(){
   final f=buttonFloor();final g=group(f);
   final raw=g.toJson()..remove('relayId');
   expect(()=>ElectricalLightControlService.put(f,ElectricalLightGroup.fromJson(raw)),throwsFormatException);
   f.electricalPoints.firstWhere((p)=>p.id=='s2').deviceCatalogId='switch.one';
   expect(()=>ElectricalLightControlService.put(f,g),throwsFormatException);
 });
 testWidgets('P22.5 press and release via preview, no writes',(tester)async{
   tester.view.physicalSize=const Size(390,844);
   tester.view.devicePixelRatio=1;
   addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
   final f=buttonFloor();final n=ElectricalLightControlService.put(f,group(f));
   final before=n.toJson();var saves=0;
   await tester.pumpWidget(ElectricalLabApp(floor:n,onChanged:()async{saves++;}));
   await tester.pumpAndSettle();
   await tester.tap(find.byKey(const ValueKey('electrical-light-preview')));
   await tester.pumpAndSettle();
   final plan=find.byWidgetPredicate((w)=>w is CustomPaint&&w.painter is ElectricalPlanPainter);
   ElectricalPlanPainter paint()=>tester.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter;
   final controller=n.electricalPoints.firstWhere((p)=>p.id=='s1');
   await tester.tapAt(tester.getTopLeft(plan)+paint().marker(controller));await tester.pumpAndSettle();
   expect(paint().previewLightIds,{'l1'});
   await tester.tap(find.byKey(const ValueKey('light-preview-impulse-pulse')));await tester.pumpAndSettle();
   expect(paint().previewLightIds,isEmpty);
   expect(saves,0);expect(n.toJson(),before);
   expect(tester.takeException(),isNull);
 });
}

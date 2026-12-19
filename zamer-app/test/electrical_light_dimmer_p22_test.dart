import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_light_control_service.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';

FloorPlan dimmerFloor(){
  final f=electricalLabFixture();
  final point=f.electricalPoints.firstWhere((p)=>p.id=='s1');
  point.deviceCatalogId='switch.dimmer';
  final o=ElectricalLightControlService.options(point).single;
  return ElectricalLightControlService.put(f,ElectricalLightGroup(id:'dim',name:'Диммер',pointId:o.pointId,
    mechanismId:o.mechanismId,channel:o.channel,lightIds:['l1','l2']));
}

void main(){
 test('P22.4 dimmer level applies to all targets without persistence',(){
   final f=dimmerFloor();final before=f.toJson();
   expect(ElectricalLightControlService.isDimmer(f,f.lightGroups.single),isTrue);
   expect(ElectricalLightControlService.lightLevels(f,{'dim'},{'dim':.35}),{'l1':.35,'l2':.35});
   expect(ElectricalLightControlService.lightLevels(f,{'dim'},{'dim':0}),isEmpty);
   expect(ElectricalLightControlService.lightLevels(f,{}, {'dim':.8}),isEmpty);
   expect(ElectricalLightControlService.lightLevels(f,{'dim'},{'dim':2}),{'l1':1.0,'l2':1.0});
   expect(ElectricalLightControlService.lightLevels(f,{'dim'},{'dim':double.nan}),isEmpty);
   expect(f.toJson(),before);
 });
 test('dimmer cannot be mixed into multi-location group',(){
   final f=dimmerFloor();
   final bad=f.lightGroups.single.withControllers([const ElectricalLightControlRef('s2','m1',1)]);
   expect(()=>ElectricalLightControlService.put(f,bad),throwsFormatException);
 });
 testWidgets('P22.4 slider sets normalized preview and retains level on reactivation',(tester)async{
   tester.view.physicalSize=const Size(390,844);
   tester.view.devicePixelRatio=1;
   addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
   final f=dimmerFloor();final before=f.toJson();var saves=0;
   await tester.pumpWidget(ElectricalLabApp(floor:f,onChanged:()async{saves++;}));
   await tester.pumpAndSettle();
   await tester.tap(find.byKey(const ValueKey('electrical-light-preview')));
   await tester.pumpAndSettle();
   final plan=find.byWidgetPredicate((w)=>w is CustomPaint&&w.painter is ElectricalPlanPainter);
   ElectricalPlanPainter paint()=>tester.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter;
   final controller=f.electricalPoints.firstWhere((p)=>p.id=='s1');
   await tester.tapAt(tester.getTopLeft(plan)+paint().marker(controller));await tester.pumpAndSettle();
   final slider=find.byKey(const ValueKey('light-preview-dimmer-dim'));
   tester.widget<Slider>(slider).onChanged!(.42);await tester.pumpAndSettle();
   expect(paint().previewLightLevels,{'l1':.42,'l2':.42});
   tester.widget<Slider>(slider).onChanged!(0);await tester.pumpAndSettle();
   expect(paint().previewLightLevels,isEmpty);
   await tester.tap(find.byKey(const ValueKey('light-preview-key-dim')));await tester.pumpAndSettle();
   expect(paint().previewLightLevels,{'l1':.42,'l2':.42});
   await tester.tap(find.byKey(const ValueKey('light-preview-close')));await tester.pumpAndSettle();
   expect(saves,0);expect(f.toJson(),before);
   expect(tester.takeException(),isNull);
 });
}

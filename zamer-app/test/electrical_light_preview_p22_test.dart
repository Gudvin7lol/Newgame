import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_light_control_service.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';

FloorPlan twoKeys(){
  final f=electricalLabFixture();
  final point=f.electricalPoints.firstWhere((p)=>p.id=='s1');
  point.modules[0]=ElectricalModuleType.switch2;
  final opts=ElectricalLightControlService.options(point);
  var copy=f;
  for(var i=0;i<2;i++){
    final o=opts[i];
    copy=ElectricalLightControlService.put(copy,ElectricalLightGroup(
      id:'g${i+1}',name:'Группа ${i+1}',pointId:o.pointId,
      mechanismId:o.mechanismId,channel:o.channel,lightIds:['l${i+1}']));
  }
  return copy;
}

void main(){
 test('P22.2 independent key states never modify floor or circuit',(){
   final f=twoKeys();final before=f.toJson();
   var active=<String>{};
   active=ElectricalLightControlService.toggle(f,active,'g1');
   expect(ElectricalLightControlService.litIds(f,active),{'l1'});
   active=ElectricalLightControlService.toggle(f,active,'g2');
   expect(ElectricalLightControlService.litIds(f,active),{'l1','l2'});
   active=ElectricalLightControlService.toggle(f,active,'g1');
   expect(ElectricalLightControlService.litIds(f,active),{'l2'});
   expect(ElectricalLightControlService.toggle(f,active,'absent'),{'g2'});
   expect(f.toJson(),before);
 });
 test('invalid groups are not energized in preview',(){
   final f=twoKeys();
   f.electricalPoints.removeWhere((p)=>p.id=='l1');
   expect(ElectricalLightControlService.litIds(f,{'g1','g2'}),{'l2'});
   expect(ElectricalLightControlService.toggle(f,{},'g1'),isEmpty);
 });
 testWidgets('P22.2 tap controller then independent keys and reset without save',(tester)async{
   tester.view.physicalSize=const Size(390,844);
   tester.view.devicePixelRatio=1;
   addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
   final f=twoKeys();final before=f.toJson();var saves=0;
   await tester.pumpWidget(ElectricalLabApp(floor:f,onChanged:()async{saves++;}));
   await tester.pumpAndSettle();
   await tester.tap(find.byKey(const ValueKey('electrical-light-preview')));
   await tester.pumpAndSettle();
   final plan=find.byWidgetPredicate((w)=>w is CustomPaint&&w.painter is ElectricalPlanPainter);
   ElectricalPlanPainter paint()=>tester.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter;
   final controller=f.electricalPoints.firstWhere((p)=>p.id=='s1');
   await tester.tapAt(tester.getTopLeft(plan)+paint().marker(controller));await tester.pumpAndSettle();
   await tester.tap(find.byKey(const ValueKey('light-preview-key-g1')));await tester.pumpAndSettle();
   expect(paint().previewLightIds,{'l1'});
   await tester.tap(find.byKey(const ValueKey('light-preview-key-g2')));await tester.pumpAndSettle();
   expect(paint().previewLightIds,{'l1','l2'});
   await tester.tap(find.byKey(const ValueKey('light-preview-reset')));await tester.pumpAndSettle();
   expect(paint().previewLightIds,isEmpty);
   await tester.tap(find.byKey(const ValueKey('light-preview-close')));await tester.pumpAndSettle();
   expect(paint().lightPreview,isFalse);
   expect(saves,0);expect(f.toJson(),before);
   expect(tester.takeException(),isNull);
 });
}

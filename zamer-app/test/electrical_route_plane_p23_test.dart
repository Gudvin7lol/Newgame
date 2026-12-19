import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/electrical_route_3d.dart';
import 'package:zamer_app/services/electrical_route_service.dart';
import 'package:zamer_app/widgets/electrical_route_editor.dart';
import 'electrical_routes_p3_test.dart' show routeFixture;

void main(){
 test('P23.1 explicit overhead geometry includes both vertical legs',(){
   final f=routeFixture();final before=f.toJson();
   final cable=f.electricalNetwork!.cables.single;
   final route=ElectricalRouteService.planeCandidate(f,cable,planeZMm:2500,
     planeMethod:ElectricalInstallationMethod.aboveCeiling,xFirst:true,routeId:'r');
   final m=ElectricalRouteService.measure(f,route,reserveMm:200);
   expect(m.legLengthsMm,[2200,1000,500,1900]);
   expect(m.geometricMm,5600);
   expect(m.procurementLengthMm,5800);
   expect(route.methods,[ElectricalInstallationMethod.unspecified,ElectricalInstallationMethod.aboveCeiling,
     ElectricalInstallationMethod.aboveCeiling,ElectricalInstallationMethod.unspecified]);
   expect(route.source,ElectricalPathSource.unspecified);
   expect(f.toJson(),before);
 });
 test('P23.1 floor draft and alternate bend order are explicit',(){
   final f=routeFixture();final c=f.electricalNetwork!.cables.single;
   final r=ElectricalRouteService.planeCandidate(f,c,planeZMm:-50,
     planeMethod:ElectricalInstallationMethod.inFloor,xFirst:false,routeId:'r');
   expect(r.vertices[2].xMm,0);expect(r.vertices[2].yMm,500);
   expect(ElectricalRouteService.measure(f,r).geometricMm,2500);
   expect(ElectricalRouteService.measure(f,r).procurementLengthMm,isNull);
   expect(()=>ElectricalRouteService.planeCandidate(f,c,planeZMm:double.nan,
     planeMethod:ElectricalInstallationMethod.inFloor,xFirst:false,routeId:'r'),throwsFormatException);
 });
 testWidgets('P23.1 route preset saves detached geometry with unknown reserve',(tester)async{
   tester.view.physicalSize=const Size(390,844);tester.view.devicePixelRatio=1;
   addTearDown(tester.view.resetPhysicalSize);addTearDown(tester.view.resetDevicePixelRatio);
   final f=routeFixture();final before=f.toJson();ElectricalRouteEditResult? result;
   await tester.pumpWidget(MaterialApp(home:Builder(builder:(context)=>Scaffold(body:TextButton(
     child:const Text('Редактор'),onPressed:()async{
       result=await Navigator.push<ElectricalRouteEditResult>(context,MaterialPageRoute(builder:(_)=>
         ElectricalRouteEditor(floor:f,cable:f.electricalNetwork!.cables.single)));
     })))));
   await tester.tap(find.text('Редактор'));await tester.pumpAndSettle();
   final preset=find.byKey(const ValueKey('route-plane-draft'));
   await tester.ensureVisible(preset);await tester.tap(preset);await tester.pumpAndSettle();
   await tester.enterText(find.byKey(const ValueKey('route-plane-z')),'2500');
   await tester.pumpAndSettle();
   final apply=find.byKey(const ValueKey('route-plane-apply'));
   expect(tester.widget<FilledButton>(apply).onPressed,isNotNull);
   await tester.ensureVisible(apply);await tester.tap(apply);await tester.pumpAndSettle();
   expect(tester.widget<FilledButton>(find.byKey(const ValueKey('route-save'))).onPressed,isNotNull);
   await tester.tap(find.byKey(const ValueKey('route-save')));await tester.pumpAndSettle();
   expect(result?.reserveMm,isNull);expect(result?.path.vertices.length,5);
   expect(f.toJson(),before);expect(tester.takeException(),isNull);
 });
}

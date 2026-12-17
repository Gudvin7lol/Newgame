import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/electrical_route_3d.dart';
import 'package:zamer_app/services/electrical_route_service.dart';
import 'package:zamer_app/widgets/electrical_route_plan_preview.dart';
import 'electrical_routes_p3_test.dart' show routeFixture;

void main(){
 test('P23.2 world and screen use same transform and 10 mm snap',(){
   final tx=ElectricalRoutePlanTransform(const Size(350,285),const [
     ElectricalRouteVertex(xMm:0,yMm:0,zMm:0),
     ElectricalRouteVertex(xMm:4000,yMm:3000,zMm:0),
   ]);
   final p=tx.world(tx.screen(const ElectricalRouteVertex(xMm:1220,yMm:870,zMm:0)),2500);
   expect(p.xMm,1220);expect(p.yMm,870);expect(p.zMm,2500);
 });
 test('P23.2 waypoint detour preserves true XYZ length and no implicit reserve',(){
   final f=routeFixture();final before=f.toJson();
   final route=ElectricalRouteService.planeCandidate(f,f.electricalNetwork!.cables.single,
     planeZMm:2500,planeMethod:ElectricalInstallationMethod.aboveCeiling,xFirst:true,routeId:'r',
     waypoints:const [ElectricalRouteVertex(xMm:0,yMm:1000,zMm:0)]);
   final m=ElectricalRouteService.measure(f,route);
   expect(m.geometricMm,6600);
   expect(m.procurementLengthMm,isNull);
   expect(f.toJson(),before);
 });
 testWidgets('P23.2 tap preview returns world point',(tester)async{
   ElectricalRouteVertex? hit;
   await tester.pumpWidget(MaterialApp(home:Scaffold(body:ElectricalRoutePlanPreview(
     vertices:const [ElectricalRouteVertex(xMm:0,yMm:0,zMm:300)],
     target:const ElectricalRouteVertex(xMm:1000,yMm:500,zMm:600),
     onWaypoint:(v)=>hit=v))));
   final view=find.byKey(const ValueKey('route-plan-touch'));
   await tester.tapAt(tester.getCenter(view));
   expect(hit?.xMm,500);expect(hit?.yMm,250);
   expect(tester.takeException(),isNull);
 });
}

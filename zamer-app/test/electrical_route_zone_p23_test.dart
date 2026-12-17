import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/electrical_route_3d.dart';
import 'package:zamer_app/services/electrical_route_service.dart';
import 'package:zamer_app/services/electrical_route_zone_search.dart';
import 'electrical_routes_p3_test.dart' show routeFixture;

void main(){
 test('P23.3 A* finds shortest orthogonal detour around explicit clearance',(){
   final f=routeFixture();final before=f.toJson();
   f.electricalPoints.last.yMm=0;
   final route=ElectricalRouteZoneSearch.candidate(f,f.electricalNetwork!.cables.single,
     allowed:const ElectricalRouteZone(-100,-500,1100,500),
     excluded:const [ElectricalRouteZone(400,-100,600,100)],clearanceMm:20,
     planeZMm:2500,planeMethod:ElectricalInstallationMethod.aboveCeiling,routeId:'r');
   expect(ElectricalRouteService.measure(f,route).geometricMm,5340);
   final obstacle=const ElectricalRouteZone(380,-120,620,120);
   for(var i=1;i<route.vertices.length;i++){
     final a=route.vertices[i-1],b=route.vertices[i];
     if(a.zMm==b.zMm)expect(obstacle.blocks(a.xMm,a.yMm,b.xMm,b.yMm),isFalse);
   }
   expect(route.source,ElectricalPathSource.unspecified);
   expect(route.note,contains('Черновик A*'));
   f.electricalPoints.last.yMm=500;expect(f.toJson(),before);
 });
 test('no route when exclusion separates the entire permitted zone',(){
   final f=routeFixture();
   expect(()=>ElectricalRouteZoneSearch.candidate(f,f.electricalNetwork!.cables.single,
     allowed:const ElectricalRouteZone(-100,-100,1100,600),
     excluded:const [ElectricalRouteZone(450,-200,550,700)],clearanceMm:10,
     planeZMm:2500,planeMethod:ElectricalInstallationMethod.aboveCeiling,routeId:'r'),throwsFormatException);
 });
 test('invalid region and blocked endpoints are rejected',(){
   final f=routeFixture();
   expect(()=>ElectricalRouteZoneSearch.candidate(f,f.electricalNetwork!.cables.single,
     allowed:const ElectricalRouteZone(-100,-100,1100,600),
     excluded:const [ElectricalRouteZone(-10,-10,10,10)],clearanceMm:10,
     planeZMm:2500,planeMethod:ElectricalInstallationMethod.aboveCeiling,routeId:'r'),throwsFormatException);
 });
}

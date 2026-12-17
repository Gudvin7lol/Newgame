import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_room_geometry.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'electrical_frame_fan_p15_test.dart' show fixture;
import 'electrical_lab_batch_p20_test.dart' show socket;

void main(){
 test('P20.9 opposite wall faces have distinct pickable markers without moving CAD points',(){
   final f=fixture();
   final a=socket('a',1000,300);
   final b=socket('b',1000,300)..wallSide=-1;
   f.electricalPoints.addAll([a,b]);
   final before=f.toJson();
   const k=.08;
   final painter=ElectricalPlanPainter(floor:f,scale:k,origin:Offset.zero,faceMarkers:true);
   final ma=painter.marker(a), mb=painter.marker(b);
   expect(ma.dy,greaterThan(0));
   expect(mb.dy,lessThan(0));
   expect(ma.dx,mb.dx);
   expect(ElectricalRoomGeometry.hitMarker(f,f.electricalPoints,ma/k,k,20)?.id,'a');
   expect(ElectricalRoomGeometry.hitMarker(f,f.electricalPoints,mb/k,k,20)?.id,'b');
   expect(f.toJson(),before);
 });
}

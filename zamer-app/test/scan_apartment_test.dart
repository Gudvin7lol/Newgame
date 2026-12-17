import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import '../lib/scan/scan_room.dart';
import '../lib/scan/scan_opening.dart';
import '../lib/scan/scan_apartment.dart';
void main(){
  final room=ScanRoom(const [ScanPoint(0,0),ScanPoint(4000,0),ScanPoint(4000,3000),ScanPoint(0,3000)],heightMm:2700);
  const a=ScanOpening(1,OpeningKind.door,1000,900,0,2100);
  const b=ScanOpening(3,OpeningKind.door,1100,900,0,2100);
  test('rigid doorway alignment preserves area and gap',(){
    final project=ScanApartment().add('Hall',room,[a]).add('Room',room,[b]).join(0,0,1,0,150);
    expect(project.rooms[1].world.first.x,closeTo(4150,0.001));
    expect(project.rooms[1].room.areaM2,12);
    expect(project.totalArea,24);
    expect(project.doorUsed(0,0),isTrue);
    final restored=ScanApartment.fromJson(jsonDecode(jsonEncode(project.toJson())) as Map<String,dynamic>);
    expect(restored.rooms[1].world.first.x,closeTo(4150,0.001));
  });
  test('touching boundary allowed but overlap rejected',(){
    final project=ScanApartment().add('Hall',room,[a]).add('Room',room,[b]).join(0,0,1,0,0);
    expect(footprintsOverlap(project.rooms[0].world,project.rooms[1].world),isFalse);
    expect(footprintsOverlap(room.corners,room.corners),isTrue);
  });
  test('invalid join and door mismatch rejected',(){
    final p=ScanApartment().add('Hall',room,[a]).add('Room',room,[const ScanOpening(3,OpeningKind.door,1000,600,0,2100)]);
    expect(()=>p.join(0,0,1,0,100),throwsArgumentError);
    expect(()=>p.join(0,0,1,0,-1),throwsArgumentError);
  });
}

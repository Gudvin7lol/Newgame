import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/widgets/electrical_lab_elevation_screen.dart';
import 'package:zamer_app/services/electrical_wall_elevation_service.dart';
import 'electrical_assigned_datums_p10_test.dart' show assignmentFixture;

void main() {
  test('P20.3 uniform scale and mirror preserve physical geometry', () {
    final floor = assignmentFixture();
    final a = ElectricalWallElevationService.build(floor,'w',wallSide:1);
    final b = ElectricalWallElevationService.build(floor,'w',wallSide:-1);
    expect(a.points.single.pointId,'socket');
    expect(b.points.single.pointId,'opposite');
    const size = Size(390,500);
    final p = ElectricalLabElevationPainter(data:a,reverse:false,dark:true);
    final q = ElectricalLabElevationPainter(data:b,reverse:true,dark:true);
    final r = p.wallBounds(size);
    expect(r.width/r.height,closeTo(a.lengthMm/a.heightMm,.0001));
    expect(p.project(size,0,0).dx,q.project(size,b.lengthMm,0).dx);
    expect(p.project(size,a.lengthMm,0).dx,q.project(size,0,0).dx);
    final device = a.points.single;
    expect(p.hitPoint(size,p.project(size,device.uMm,device.zMm)),'socket');
  });

  testWidgets('P20.3 drawing selection delegates edit without copying floor', (tester) async {
    tester.view.physicalSize = const Size(390,844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor = assignmentFixture();
    final before = floor.toJson();
    String? selected, edit;
    await tester.pumpWidget(MaterialApp(home: ElectricalLabElevationScreen(
      floor: floor, initialWallId:'w',initialSide:1,
      onSelect:(id)=>selected=id,
      onEditDistance:(id) async { edit=id; },
      onEditHeight:(id) async { edit=id; },
    )));
    await tester.pumpAndSettle();
    final drawing = find.byKey(const ValueKey('lab-elevation-drawing'));
    final p = tester.widget<CustomPaint>(drawing).painter! as ElectricalLabElevationPainter;
    final point = p.data.points.single;
    await tester.tapAt(tester.getTopLeft(drawing)+p.project(tester.getSize(drawing),point.uMm,point.zMm));
    await tester.pumpAndSettle();
    expect(selected,'socket');
    await tester.tap(find.byKey(const ValueKey('lab-elevation-edit-height')));
    await tester.pumpAndSettle();
    expect(edit,'socket');
    expect(floor.toJson(),before);
    await tester.tap(find.text('Б').first);
    await tester.pumpAndSettle();
    final other = tester.widget<CustomPaint>(drawing).painter! as ElectricalLabElevationPainter;
    expect(other.reverse,isTrue);
    expect(other.data.points.single.pointId,'opposite');
    expect(selected,isNull);
    expect(tester.takeException(),isNull);
  });
}

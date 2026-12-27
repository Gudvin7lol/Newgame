import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/precision_plan.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/putty_takeoff.dart';
import 'package:zamer_app/widgets/putty_sheet.dart';

FloorPlan example(String id) => PrecisionPlan.preview(
  FloorPlan(id: id, name: id), PlanEdit.room, [0, 0, 4000, 3000, 100, 0]);

void main() {
  test('weekly wall takeoff, retained tile persists and a resized opening updates totals', () {
    final f = example('1');
    f.walls.first.openings.add(WallOpening(id:'d',type:OpeningType.door,
        widthMm:900,heightMm:2100,offsetFromStartMm:500));
    f.walls.last.openings.add(WallOpening(id:'w',type:OpeningType.window,
        widthMm:1200,heightMm:1500,offsetFromStartMm:500,sillHeightMm:800));
    GeometryService.syncRoomMetadata(f);
    f.roomMetas.single.retainedTileM2 = 8;
    final g = FloorPlan.fromJson(f.toJson());
    final room = PuttyRoom.collect([g]).single;
    expect(room.walls+room.openings,closeTo(37.8,1e-8));
    expect(room.walls,closeTo(34.11,1e-8));
    PuttyTakeoff calculate() => PuttyTakeoff(PuttyRoom.collect([g]),kgPerLayer:1,layers:1,bagKg:20);
    expect(calculate().area,closeTo(26.11,1e-8));
    g.walls.first.openings.first.widthMm=1000;
    expect(calculate().area,closeTo(25.90,1e-8));
  });
  test('140 square metres at 1.5 mm and ten percent spare', () {
    final order=PuttyTakeoff(const [PuttyRoom('f','a','A',140,0,0)],
      kgPerLayer:1.2,thicknessMm:1.5,layers:1,bagKg:20,reservePercent:10);
    expect(order.kg,closeTo(277.2,1e-8));
    expect(order.bags,14);
  });
  test('4x3, 2700, deduct door and window, reserve on all coats', () {
    final f = example('1');
    f.walls.first.openings.add(WallOpening(id: 'd', type: OpeningType.door,
        widthMm: 900, heightMm: 2000, offsetFromStartMm: 500));
    f.walls.last.openings.add(WallOpening(id: 'w', type: OpeningType.window,
        widthMm: 1200, heightMm: 1500, sillHeightMm: 800, offsetFromStartMm: 500));
    final rooms = PuttyRoom.collect([f]);
    final result = PuttyTakeoff(rooms, kgPerLayer: 1.2, layers: 2, bagKg: 20, reservePercent: 10);
    expect(result.area, closeTo(34.2, 1e-8));
    expect(result.kg, closeTo(90.288, 1e-8));
    expect(result.bags, 5);
  });
  test('sum kg before rounding bags across floors', () {
    final rooms = PuttyRoom.collect([example('1'), example('2')]);
    expect(rooms, hasLength(2));
    final all = PuttyTakeoff(rooms, kgPerLayer: 1, layers: 1, bagKg: 25, walls: false, ceiling: true);
    expect(all.kg, closeTo(24, .001));
    expect(all.bags, 1);
    expect(() => PuttyTakeoff(rooms, kgPerLayer: 1, layers: 1, bagKg: 0), throwsArgumentError);
  });
  testWidgets('room to apartment, decimal comma and live recalculation', (tester) async {
    final rooms = PuttyRoom.collect([example('1'), example('2')]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PuttySheet(rooms, initialRoom: rooms.first))));
    expect(find.text('37,80 кг  ·  2 меш.'), findsOneWidget);
    await tester.tap(find.byType(DropdownButton<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Вся квартира').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('putty-rate')), '1,5');
    await tester.pump();
    expect(find.text('113,40 кг  ·  6 меш.'), findsOneWidget);
  });
}

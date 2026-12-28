import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';



import 'package:zamer_app/services/budget_service.dart';
import 'package:zamer_app/services/estimate_service.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/precision_plan.dart';
import 'package:zamer_app/services/procurement_service.dart';
import 'package:zamer_app/services/putty_takeoff.dart';


import 'package:zamer_app/widgets/putty_sheet.dart';

FloorPlan _room(String id) {
  final floor = PrecisionPlan.preview(FloorPlan(id: id, name: id),
      PlanEdit.room, [0, 0, 4000, 3000, 100, 0]);
  floor.walls.first.openings.add(WallOpening(id: 'd', type: OpeningType.door,
      widthMm: 900, heightMm: 2100, offsetFromStartMm: 500));
  floor.walls.last.openings.add(WallOpening(id: 'w', type: OpeningType.window,
      widthMm: 1200, heightMm: 1500, offsetFromStartMm: 500, sillHeightMm: 800));
  GeometryService.syncRoomMetadata(floor);
  return floor;
}

double _qty(ProjectEstimate estimate, String name) =>
    estimate.lines.singleWhere((line) => line.name == name).quantity;


void main() {
  test('140 m² from two rooms, pack once, price and payment survive editing', () {
    final floors = [_room('one'), _room('two')];
    for (final f in floors) {
      f.defaultHeightMm = 5000;
      for (final w in f.walls) {
        w.openings.clear();
        w.heightOverrideMm = 5000;
      }
      f.roomMetas.single.materials
        ..puttyCoats = 1 ..puttyThicknessMm = 1.5 ..puttyKgM2Coat = 1.2
        ..puttyReservePct = 10 ..puttyBagKg = 20;
    }
    final p = MeasureProject(id: 'p', name: 'Дом', floors: floors);
    final first = EstimateService.buildPurchases(p).lines.singleWhere((l) => l.name == 'Шпаклёвка');
    expect(_qty(EstimateService.build(p), 'Шпаклёвка'), closeTo(277.2, 1e-6));
    expect(first.quantity, 14);
    p.unitPrices[first.key] = 900;
    final purchase = ProcurementService.recordWithPayment(p, estimateKey: first.key,
        quantity: 3, paidAmount: 2700);
    floors.first.walls.first.openings.add(WallOpening(id: 'd', type: OpeningType.door,
        widthMm: 1500, heightMm: 2200, offsetFromStartMm: 600));
    final restored = MeasureProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String,dynamic>);
    final cover = ProcurementService.coverage(restored).singleWhere((v) => v.line.key == first.key);
    expect(_qty(EstimateService.build(restored), 'Шпаклёвка'), closeTo(136.7 * 1.98, 1e-6));
    expect(cover.line.total, 12600);
    expect(cover.remaining, 11);
    expect(ProcurementService.paidForPurchase(restored, purchase.id), 2700);
  });

  test('wallpaper prep, separate glass waste, glue only on used area, no paint', () {
    final f = _room('a');
    final p = MeasureProject(id: 'a', name: 'Дом', floors: [f]);
    f.roomMetas.single..retainedTileM2 = 8;
    f.roomMetas.single.materials..underWallpaper = true ..glassFleece = true
       ..fleeceRollM2 = 25 ..fleeceWastePct = 10 ..fleeceGlueKgM2 = .25 ..fleeceGluePackKg = 5;
    final materials = EstimateService.build(p);
    expect(_qty(materials, 'Стеклохолст'), closeTo(26.11 * 1.1, 1e-6));
    expect(_qty(materials, 'Клей для стеклохолста'), closeTo(26.11 * .25, 1e-6));
    expect(_qty(EstimateService.buildPurchases(p), 'Стеклохолст'), 2);
    expect(_qty(EstimateService.buildWork(p), 'Наклейка стеклохолста'), closeTo(26.11, 1e-6));
    expect(EstimateService.buildWork(p).lines.any((l) => l.name == 'Покраска стен'), isFalse);
    expect(materials.lines.any((l) => l.name == 'Краска для стен'), isFalse);
    final r = PuttyRoom.collect([f]).single;
    expect(r.windowReveals, closeTo(4.2, 1e-6));
    expect(r.doorReveals, closeTo(5.1, 1e-6));
  });

  test('incomplete glass and screed norms flagged, no fake quantities', () {
    final f = _room('a');
    final p = MeasureProject(id: 'a', name: 'Дом', floors: [f]);
    f.roomMetas.single.materials..glassFleece = true ..roomScreed = true;
    expect(EstimateService.quantityIssues(p), hasLength(2));
    expect(BudgetService.review(p).completeEstimate, isFalse);
    expect(EstimateService.build(p).lines.any((l) => l.name == 'Стеклохолст'), isFalse);
  });

  test('layer thickness replaces estimated screed and follows area', () {
    final f = _room('a');
    final p = MeasureProject(id: 'a', name: 'Дом', floors: [f]);
    f.roomMetas.single.materials..roomScreed = true ..screedMm = 40
      ..screedKgM2Mm = 1.8 ..screedWastePct = 5 ..screedBagKg = 25;
    expect(_qty(EstimateService.buildWork(p), 'Устройство стяжки пола'), closeTo(12, 1e-7));
    expect(_qty(EstimateService.build(p), 'Сухая смесь для стяжки'), closeTo(907.2, 1e-7));
    expect(_qty(EstimateService.buildPurchases(p), 'Сухая смесь для стяжки'), 37);
  });

  testWidgets('CAD mixed decimal input is a draft until applied', (tester) async {
    final f = _room('a');
    final rooms = PuttyRoom.collect([f]);
    RoomMaterialSettings? applied;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: PuttySheet(rooms,
        initialRoom: rooms.single, floorId: f.id,
        onApply: (_, s, tile) async { applied = s; }))));
    await tester.enterText(find.byKey(const ValueKey('putty-thickness')), '1,5');
    await tester.pump();
    expect(f.roomMetas.single.materials.puttyThicknessMm, 1);
    final apply = find.text('Применить к комнате');
    await tester.ensureVisible(apply);
    await tester.pumpAndSettle();
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(applied?.puttyThicknessMm, 1.5);
  });
}

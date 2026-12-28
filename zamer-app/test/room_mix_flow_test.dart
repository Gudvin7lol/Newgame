import 'dart:convert';
import 'dart:io';
import 'package:zamer_app/models/work_board.dart';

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
      f.roomMetas.single.ceilingHeightMm = 5000;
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
    final order = ApartmentPuttyOrder(PuttyRoom.collect(floors));
    expect(order.totalM2, closeTo(140, 1e-6));
    expect(order.bags, {20.0: 14});
    p.unitPrices[first.key] = 900;
    final purchase = ProcurementService.recordWithPayment(p, estimateKey: first.key,
        quantity: 3, paidAmount: 2700);
    floors.first.walls.first.openings.add(WallOpening(id: 'd', type: OpeningType.door,
        widthMm: 3000, heightMm: 3000, offsetFromStartMm: 600));
    final restored = MeasureProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String,dynamic>);
    final cover = ProcurementService.coverage(restored).singleWhere((v) => v.line.key == first.key);
    expect(_qty(EstimateService.build(restored), 'Шпаклёвка'), closeTo(131 * 1.98, 1e-6));
    expect(cover.line.total, 11700);
    expect(cover.remaining, 10);
    expect(ProcurementService.paidForPurchase(restored, purchase.id), 2700);
  });

  test('wallpaper prep, separate glass waste, glue only on used area, no paint', () {
    final f = _room('a');
    final p = MeasureProject(id: 'a', name: 'Дом', floors: [f]);
    f.roomMetas.single.retainedTileM2 = 8;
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
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Builder(builder: (context) =>
      TextButton(onPressed: () => showModalBottomSheet<void>(context: context,
        isScrollControlled: true, builder: (_) => PuttySheet(rooms,
          initialRoom: rooms.single, floorId: f.id,
          onApply: (_, s, tile) async { applied = s; })), child: const Text('Открыть'))))));
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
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

  test('APT-150 legacy file, mixed pack sizes and manual quantities agree after save', () {
    final raw = File('test/fixtures/apt150.json').readAsStringSync();
    final p = MeasureProject.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    final floor = p.floors.single;
    GeometryService.syncRoomMetadata(floor);
    expect(floor.roomMetas, hasLength(9));
    final a = floor.roomMetas.first;
    a.materials..wallTile = false ..puttyBagKg = 15 ..puttyCoats = 2
      ..puttyKgM2Coat = 1.1 ..puttyThicknessMm = .7 ..puttyReservePct = 7;
    floor.roomMetas[1].materials.wallPutty = false;
    final date = DateTime(2026, 12, 28);
    p.workBoard.tasks.add(WorkTask(id: 'override', title: 'Шпаклёвка стен',
        floorId: floor.id, roomId: a.id, quantity: 11, quantityOverride: true,
        start: date, finish: date, unit: 'м²', hours: 2, operationCode: 'wall_putty'));
    final saved = MeasureProject.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String,dynamic>);
    final rooms = PuttyRoom.collect(saved.floors, board: saved.workBoard);
    final order = ApartmentPuttyOrder(rooms);
    expect(order.issues, isEmpty);
    expect(order.rows.where((e) => e.$1.manualPuttyM2 == 11).single.$2.area, 11);
    expect(order.bags[15], 2);
    expect(_qty(EstimateService.build(saved), 'Шпаклёвка'), closeTo(order.totalKg, .00001));
    expect(_qty(EstimateService.buildWork(saved), 'Шпаклёвка стен'), closeTo(order.totalM2, .00001));
    final lines = EstimateService.buildPurchases(saved).lines.where((l) => l.name == 'Шпаклёвка');
    expect(lines.length, 2);
    for (final e in order.bags.entries) {
      expect(lines.singleWhere((l) => l.key.endsWith('${e.key.toStringAsFixed(6)} кг')).quantity, e.value);
    }
    expect(saved.floors.single.planObjects.length, 46);
  });

  test('per-room specifications round after aggregation, manual trial stays separate', () {
    final rooms = [_room('one'), _room('two')];
    for (final f in rooms) {
      f.roomMetas.single.materials..puttyCoats = 1 ..puttyKgM2Coat = .25;
    }
    final order = ApartmentPuttyOrder(PuttyRoom.collect(rooms));
    expect(order.totalKg, closeTo(17.055, 1e-5));
    expect(order.bags, {20.0: 1});
    rooms.last.roomMetas.single.materials.puttyBagKg = 15;
    expect(ApartmentPuttyOrder(PuttyRoom.collect(rooms)).bags, {20.0: 1, 15.0: 1});
  });

  testWidgets('apartment opens with saved room rates, switching to trial is reversible', (t) async {
    final f = _room('a');
    f.roomMetas.single.materials..puttyCoats = 1 ..puttyKgM2Coat = 2;
    await t.pumpWidget(MaterialApp(home: Scaffold(body: PuttySheet(
        PuttyRoom.collect([f]), floorId: f.id, onApply: (_, s, tile) async {}))));
    expect(find.textContaining('68,22 кг'), findsOneWidget);
    await t.tap(find.text('Стены'));
    await t.pumpAndSettle();
    expect(find.textContaining('34,11 кг'), findsOneWidget);
    await t.tap(find.text('По комнатам'));
    await t.pumpAndSettle();
    expect(find.textContaining('68,22 кг'), findsOneWidget);
  });

  test('APT-150 batch respects existing room details and saves once', () async {
    final p = MeasureProject.fromJson(jsonDecode(File('test/fixtures/apt150.json')
        .readAsStringSync()) as Map<String,dynamic>);
    final floor = p.floors.single;
    GeometryService.syncRoomMetadata(floor);
    final targets = PuttyRoom.collect([floor]).where((r) =>
        r.walls - r.newTile > 5 && r.newTile == 0).take(2).toList();
    expect(targets.length, 2);
    final keys = {for (final r in targets) r.faceKey};
    final other = floor.roomMetas.firstWhere((m) => !keys.contains(m.faceKey));
    final savedOther = jsonEncode(other.toJson());
    final first = floor.roomMetaByKey(targets.first.faceKey)!;
    first.retainedTileM2 = 2;
    first.materials..wallPaintColorArgb = 0xff123456 ..screedMm = 45;
    final recipe = RoomMaterialSettings()..underWallpaper = true
      ..puttyThicknessMm = 1.5 ..puttyCoats = 3 ..puttyReservePct = 7
      ..glassFleece = true ..fleeceGlueKgM2 = .2 ..fleeceGluePackKg = 5;
    var saves = 0;
    await WallPrepBatch.apply(floor, p.workBoard, keys, recipe, () async { saves++; });
    expect(saves, 1);
    expect(jsonEncode(other.toJson()), savedOther);
    expect(first.retainedTileM2, 2);
    expect(first.materials.wallPaintColorArgb, 0xff123456);
    expect(first.materials.screedMm, 45);
    for (final k in keys) {
      final s = floor.roomMetaByKey(k)!.materials;
      expect(s.wallPaint, isFalse);
      expect(s.puttyCoats, 3);
      expect(s.glassFleece, isTrue);
    }
    final order = ApartmentPuttyOrder(PuttyRoom.collect([floor]));
    expect(_qty(EstimateService.build(p), 'Шпаклёвка'), closeTo(order.totalKg, .00001));
  });

  test('batch rolls back failed save and refuses to replace started work', () async {
    final f = _room('one');
    final m = f.roomMetas.single;
    final board = WorkBoard();
    final before = m.materials;
    final s = RoomMaterialSettings()..puttyCoats = 4;
    await expectLater(WallPrepBatch.apply(f, board, {m.faceKey}, s,
        () async => throw StateError('save')), throwsStateError);
    expect(m.materials, same(before));
    final date = DateTime(2026,12,28);
    board.tasks.add(WorkTask(id:'task',title:'Стены',quantity:20,unit:'м²',
        floorId:f.id,roomId:m.id,operationCode:'wall_putty',done:1,
        start:date,finish:date,hours:2));
    await expectLater(WallPrepBatch.apply(f, board, {m.faceKey}, s,
        () async { fail('locked'); }), throwsStateError);
    expect(m.materials, same(before));
  });

  testWidgets('preview totals round once, locked room skipped and cancel writes nothing', (t) async {
    t.view.physicalSize = const Size(390,844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    const rooms = [
      PuttyRoom('f','a','Первая',8,0,4),
      PuttyRoom('f','b','Вторая',9,0,5),
      PuttyRoom('f','c','Третья',40,0,6),
    ];
    Set<String>? saved;
    await t.pumpWidget(MaterialApp(home:Scaffold(body:PuttySheet(rooms,
      initialRoom: rooms.first, floorId:'f', lockedFaces:const {'c'},
      onApply: (_,s,tile) async {}, onBatch:(keys,s) async {saved = keys;}))));
    final button = find.text('Выбрать комнаты');
    await t.ensureVisible(button);
    await t.pumpAndSettle();
    await t.tap(button);
    await t.pumpAndSettle();
    await t.tap(find.text('Все доступные'));
    await t.pumpAndSettle();
    expect(find.textContaining('17,00 кг · 1 меш.'), findsOneWidget);
    expect(find.textContaining('Проверьте начатые работы'), findsOneWidget);
    await t.tap(find.text('Отмена'));
    await t.pumpAndSettle();
    expect(saved, isNull);
    expect(t.takeException(), isNull);
  });
}

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/estimate_screen.dart';
import 'package:zamer_app/screens/procurement_screen.dart';
import 'package:zamer_app/services/material_service.dart';
import 'package:zamer_app/services/budget_service.dart';
import 'package:zamer_app/services/estimate_service.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/precision_plan.dart';
import 'package:zamer_app/services/procurement_service.dart';
import 'package:zamer_app/services/putty_takeoff.dart';
import 'package:zamer_app/services/work_surface_service.dart';
import 'package:zamer_app/services/work_generation_service.dart';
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

PuttyTakeoff _putty(MeasureProject p, {List<FloorPlan>? floors}) => PuttyTakeoff(
    PuttyRoom.collect(floors ?? p.floors, board: p.workBoard),
    kgPerLayer: 1, layers: 1, bagKg: 20);

void main() {
  test('legacy retained tile subtracts from actual net area once in quick '
      'putty, room materials and floor/project estimates', () {
    final a = _room('a');
    final b = _room('b');
    final room = a.roomMetas.single;
    room.retainedTileM2 = 8;
    final p = MeasureProject(id: 'p', name: 'Проект', floors: [a, b]);
    final face = GeometryService.roomFaces(a).single;
    final s = room.materials;
    s.wallPaint = false; // Putty below wallpaper does not depend on paint.
    expect(GeometryService.roomNetWallAreaM2(a, face), closeTo(34.11, 1e-8));
    expect(_putty(p, floors: [a]).area, closeTo(26.11, 1e-8));
    expect(_putty(p).area, closeTo(60.22, 1e-8));
    expect(_qty(EstimateService.buildWork(p, onlyFloor: a), 'Штукатурка стен'),
        closeTo(26.11, 1e-8));
    expect(_qty(EstimateService.buildWork(p, onlyFloor: a), 'Шпаклёвка стен'),
        closeTo(26.11, 1e-8));
    expect(_qty(EstimateService.buildWork(p), 'Штукатурка стен'),
        closeTo(60.22, 1e-8));
    final materials = EstimateService.roomMaterials(p, a, face, room);
    expect(materials.singleWhere((line) => line.name == 'Шпаклёвка').quantity,
      closeTo(26.11 * s.puttyCoats * s.puttyKgM2Coat, 1e-8));
    expect(materials.singleWhere((line) => line.name == 'Штукатурка').quantity,
      closeTo(26.11 * s.plasterThicknessMm * s.plasterKgM2Mm, 1e-8));
    expect(EstimateService.quantityIssues(p), isEmpty);

    final restored = MeasureProject.fromJson(
        jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
    expect(restored.floors.first.roomMetas.single.retainedTileM2, 8);
    expect(_putty(restored).area, closeTo(60.22, 1e-8));
  });

  test('mixed existing and planned tile is unresolved rather than double '
      'deducted; a purchase or payment is not lost on review', () {
    final floor = _room('mixed');
    final face = GeometryService.roomFaces(floor).single;
    final room = floor.roomMetas.single;
    final p = MeasureProject(id: 'p', name: 'Проект', floors: [floor]);
    WorkSurfaceService.save(p.workBoard, floor, face, {floor.walls.first.id: 1200});
    final initial = WorkSurfaceService.roomTakeoff(p.workBoard, floor, face);
    final plannedTile = initial.newTile;
    expect(plannedTile, greaterThan(0));
    expect(_putty(p).area, closeTo(34.11 - plannedTile, 1e-8));
    expect(_qty(EstimateService.buildWork(p), 'Укладка плитки стен'),
        closeTo(plannedTile, 1e-8));
    final tile = EstimateService.buildPurchases(p).lines
        .singleWhere((line) => line.name == 'Плитка на стены');
    final purchase = ProcurementService.recordWithPayment(p,
        estimateKey: tile.key, quantity: 1, paidAmount: 1000);

    room.retainedTileM2 = 8;
    final unresolved = WorkSurfaceService.roomTakeoff(p.workBoard, floor, face);
    expect(unresolved.reviewReason, contains('пересечение площадей неизвестно'));
    expect(unresolved.plasterArea, isNull);
    expect(unresolved.puttyArea, isNull);
    expect(() => _putty(p), throwsArgumentError);
    expect(EstimateService.buildWork(p).quantityIssues, hasLength(1));
    expect(WorkGenerationService.preview(p, inspections: true, includeOptional: true)
        .tasks.any((t) => WorkSurfaceService.finishCodes.contains(t.operationCode) ||
          t.operationCode == 'qc_plaster' || t.operationCode == 'wall_waterproof'), isFalse);
    expect(EstimateService.buildWork(p).lines.any((l) => l.name == 'Шпаклёвка стен'), isFalse);
    expect(EstimateService.buildWork(p).lines.any((l) => l.name == 'Штукатурка стен'), isFalse);
    expect(EstimateService.build(p).lines.any((l) => l.name == 'Шпаклёвка'), isFalse);
    expect(EstimateService.buildPurchases(p).quantityIssues, hasLength(1));
    expect(EstimateService.buildPurchases(p).lines.any((l) => l.name == 'Плитка на стены'), isFalse);
    expect(p.materialPurchases.single.id, purchase.id);
    expect(BudgetService.review(p).actualMaterials, 1000);
    expect(BudgetService.review(p).completeEstimate, isFalse);
    expect(ProcurementService.unlinked(p).single.id, purchase.id);

    // Explicit user correction removing the retained area restores the new
    // tile plan without changing the saved receipt or its payment.
    room.retainedTileM2 = 0;
    expect(EstimateService.quantityIssues(p), isEmpty);
    expect(_putty(p).area, closeTo(34.11 - plannedTile, 1e-8));
    final due = ProcurementService.coverage(p)
        .singleWhere((e) => e.line.key == tile.key);
    expect(due.purchased, 1);
    expect(BudgetService.review(p).actualMaterials, 1000);
  });

  test('invalid retained area is not clamped to zero; even fully priced '
      'remaining positions cannot certify an incomplete estimate', () {
    final floor = _room('invalid');
    final p = MeasureProject(id: 'p', name: 'Проект', floors: [floor]);
    floor.roomMetas.single.retainedTileM2 = 100;
    for (final l in EstimateService.buildWork(p).lines) {
      p.workRates[l.key] = 100;
    }
    for (final l in EstimateService.buildPurchases(p).lines) {
      p.unitPrices[l.key] = 100;
    }
    final review = BudgetService.review(p);
    expect(review.unpricedCount, 0);
    expect(review.quantityIssues, hasLength(1));
    expect(review.completeEstimate, isFalse);
    expect(review.remainingIfFullyPriced, isNull);
    expect(() => _putty(p), throwsArgumentError);
    expect(floor.roomMetas.single.retainedTileM2, 100);
  });

  testWidgets('quick putty sheet refuses ambiguous mixed areas instead of '
      'displaying a fabricated exact quantity', (tester) async {
    final floor = _room('ui');
    final p = MeasureProject(id: 'p', name: 'Проект', floors: [floor]);
    final face = GeometryService.roomFaces(floor).single;
    WorkSurfaceService.save(p.workBoard, floor, face, {floor.walls.first.id: 1200});
    floor.roomMetas.single.retainedTileM2 = 8;
    final rooms = PuttyRoom.collect([floor], board: p.workBoard);
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: PuttySheet(rooms, initialRoom: rooms.single))));
    expect(find.textContaining('пересечение площадей неизвестно'), findsOneWidget);
    expect(find.textContaining('меш.'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('estimate screen marks unresolved room scope as incomplete',
      (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor = _room('invalid');
    floor.roomMetas.single.retainedTileM2 = 100;
    final p = MeasureProject(id: 'p', name: 'Проект', floors: [floor]);
    await tester.pumpWidget(MaterialApp(home: EstimateScreen(
      project: p, onChanged: () async {})));
    await tester.pumpAndSettle();
    expect(find.textContaining('Смета неполная.'), findsOneWidget);
    expect(find.textContaining('Проверьте площадь оставляемой плитки'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  test('legacy room materials respect retained area and refuse mixed scope', () {
    final floor = _room('legacy');
    final room = floor.roomMetas.single;
    final face = GeometryService.roomFaces(floor).single;
    room.retainedTileM2 = 8;
    room.materials.wallPutty = true;
    room.materials.wallPaint = false;
    final estimate = MaterialService.roomEstimates(floor, face, room);
    expect(estimate.singleWhere((l) => l.name == 'Шпаклёвка').quantity,
      closeTo(26.11 * room.materials.puttyCoats * room.materials.puttyKgM2Coat, 1e-8));
    room.materials.wallTile = true;
    final mixed = MaterialService.roomEstimates(floor, face, room);
    expect(mixed.any((l) => l.name == 'Шпаклёвка' ||
      l.name == 'Штукатурка' || l.name == 'Плитка на стены'), isFalse);
  });

  testWidgets('procurement warns that calculated rows are incomplete and '
      'keeps unlinked purchase history', (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor = _room('mixed');
    final p = MeasureProject(id: 'p', name: 'Проект', floors: [floor]);
    final face = GeometryService.roomFaces(floor).single;
    WorkSurfaceService.save(p.workBoard, floor, face, {floor.walls.first.id: 1200});
    final tile = EstimateService.buildPurchases(p).lines
        .singleWhere((line) => line.name == 'Плитка на стены');
    final purchase = ProcurementService.recordWithPayment(p,
        estimateKey: tile.key, quantity: 1, paidAmount: 1000);
    floor.roomMetas.single.retainedTileM2 = 8;
    await tester.pumpWidget(MaterialApp(home: ProcurementScreen(
      project: p, onChanged: () async {})));
    await tester.pumpAndSettle();
    expect(find.textContaining('Ведомость неполная:'), findsOneWidget);
    expect(find.textContaining('рассчитанных позиций обеспечено'), findsOneWidget);
    expect(find.textContaining('от старой спецификации'), findsOneWidget);
    expect(ProcurementService.unlinked(p).single.id, purchase.id);
    expect(BudgetService.review(p).actualMaterials, 1000);
    expect(tester.takeException(), isNull);
  });

}

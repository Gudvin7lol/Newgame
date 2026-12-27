import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/work_board.dart';
import 'package:zamer_app/screens/finance_screen.dart';
import 'package:zamer_app/services/budget_service.dart';
import 'package:zamer_app/services/estimate_service.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/procurement_service.dart';

FloorPlan _room(String id) {
  final floor = FloorPlan(
    id: id,
    name: 'Этаж',
    nodes: [
      PlanNode(id: 'a', xMm: 0, yMm: 0),
      PlanNode(id: 'b', xMm: 3000, yMm: 0),
      PlanNode(id: 'c', xMm: 3000, yMm: 3000),
      PlanNode(id: 'd', xMm: 0, yMm: 3000),
    ],
    walls: [
      PlanWall(id: 'ab', startNodeId: 'a', endNodeId: 'b'),
      PlanWall(id: 'bc', startNodeId: 'b', endNodeId: 'c'),
      PlanWall(id: 'cd', startNodeId: 'c', endNodeId: 'd'),
      PlanWall(id: 'da', startNodeId: 'd', endNodeId: 'a'),
    ],
  );
  GeometryService.syncRoomMetadata(floor);
  floor.roomMetas.single.materials.floorPackageM2 = 2.2;
  return floor;
}

String _roomKey(FloorPlan floor) => '${floor.id}/${floor.roomMetas.single.id}';

void _widen(FloorPlan floor) {
  for (final node in floor.nodes.where((n) => n.id == 'b' || n.id == 'c')) {
    node.xMm += 1000;
  }
}

String _rub(double value) {
  final parts = value.toStringAsFixed(2).split('.');
  return parts.first.replaceAllMapped(
      RegExp(r'(\d)(?=(\d{3})+$)'), (m) => '${m[1]} ') +
      (parts.last == '00' ? '' : ',${parts.last}') + ' ₽';
}

void main() {
  test('live room costs use one estimate, allocate shared packages once, '
      'and preserve fixed values and all facts after geometry changes', () {
    final a = _room('first');
    final b = _room('second');
    final roomA = _roomKey(a);
    final roomB = _roomKey(b);
    final project = MeasureProject(
      id: 'p',
      name: 'Два помещения',
      floors: [a, b],
      finance: {
        'rooms': {roomA: 1200.0, roomB: 1300.0}
      },
      unitPrices: {'Ламинат / SPC|м²': 100},
      workRates: {'Укладка ламината|м²': 500},
    );
    final pack = EstimateService.buildPurchases(project).lines
        .singleWhere((line) => line.name == 'Ламинат / SPC');
    expect(pack.quantity, 9); // Not five separately rounded packs per room.
    project.unitPrices[pack.key] = 220;

    final accepted = WorkTask(
      id: 'accepted',
      title: 'Принятая укладка',
      operationCode: 'floor_laminate',
      floorId: a.id,
      roomId: a.roomMetas.single.id,
      start: DateTime(2026, 12, 27),
      finish: DateTime(2026, 12, 27),
      quantity: 3,
      unit: 'м²',
      hours: 2,
      done: 3,
      accepted: 3,
    );
    project.workBoard.tasks.add(accepted);
    final purchased = ProcurementService.recordWithPayment(project,
        estimateKey: pack.key, quantity: 2, paidAmount: 440);
    final savedRoomLimits = jsonEncode(project.finance['rooms']);
    final savedPurchases = jsonEncode(
        project.materialPurchases.map((p) => p.toJson()).toList());
    final savedPayments = jsonEncode(
        project.costEntries.map((p) => p.toJson()).toList());

    final before = BudgetService.review(project);
    final area = GeometryService.roomFaces(a).single.areaM2;
    expect(before.currentRoomCosts[roomA], closeTo(area * 500 + 990, .001));
    expect(before.currentRoomCosts[roomA],
        closeTo(before.currentRoomCosts[roomB]!, .001));
    expect(before.currentRoomCosts.values.fold<double>(0, (a, b) => a + b),
        closeTo(before.plannedTotal, .001));
    expect(before.plannedTotal,
        closeTo(EstimateService.buildWork(project).pricedTotal +
            EstimateService.buildPurchases(project).pricedTotal, .001));

    _widen(a);
    final after = BudgetService.review(project);
    expect(_roomKey(a), roomA);
    expect(after.currentRoomCosts[roomA],
        greaterThan(before.currentRoomCosts[roomA]!));
    expect(after.currentRoomCosts.values.fold<double>(0, (a, b) => a + b),
        closeTo(after.plannedTotal, .001));
    expect(jsonEncode(project.finance['rooms']), savedRoomLimits);
    expect(jsonEncode(project.materialPurchases.map((p) => p.toJson()).toList()),
        savedPurchases);
    expect(jsonEncode(project.costEntries.map((p) => p.toJson()).toList()),
        savedPayments);
    expect(ProcurementService.purchasedFor(project, pack.key), 2);
    expect(ProcurementService.paidForPurchase(project, purchased.id), 440);
    expect(after.actualMaterials, 440);
    expect(accepted.done, 3);
    expect(accepted.accepted, 3);
    expect(accepted.quantity, 3);
    expect(accepted.id, 'accepted');

    final restored = MeasureProject.fromJson(
        jsonDecode(jsonEncode(project.toJson())) as Map<String, dynamic>);
    final reopened = BudgetService.review(restored);
    expect(reopened.currentRoomCosts[roomA],
        closeTo(after.currentRoomCosts[roomA]!, .001));
    expect(jsonEncode(restored.finance['rooms']), savedRoomLimits);
    expect(reopened.actualMaterials, 440);
  });

  testWidgets('finance estimate tab shows live room calculation before and '
      'after a change, without applying or overwriting fixed finances',
      (tester) async {
    tester.view.physicalSize = const Size(430, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final floor = _room('floor');
    final room = _roomKey(floor);
    final project = MeasureProject(
      id: 'p',
      name: 'Квартира',
      floors: [floor],
      finance: {'rooms': {room: 1234.0}},
      workRates: {'Укладка ламината|м²': 500},
    );
    var saves = 0;
    Widget app() => MaterialApp(
      home: FinanceScreen(project: project, onChanged: () async { saves++; }),
    );

    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Смета'));
    await tester.pumpAndSettle();
    final liveRow = find.byKey(ValueKey('finance-current-room-$room'));
    await tester.scrollUntilVisible(liveRow, 150);
    final first = BudgetService.review(project).currentRoomCosts[room]!;
    expect(first, greaterThan(0));
    expect(find.descendant(of: liveRow, matching: find.text(_rub(first))),
        findsOneWidget);
    expect(find.text('1 234 ₽ ›'), findsOneWidget);
    expect(find.text('Не определён'), findsOneWidget);

    _widen(floor);
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(liveRow, 150);
    final second = BudgetService.review(project).currentRoomCosts[room]!;
    expect(second, greaterThan(first));
    expect(find.descendant(of: liveRow, matching: find.text(_rub(second))),
        findsOneWidget);
    expect(find.text('1 234 ₽ ›'), findsOneWidget);
    expect((project.finance['rooms'] as Map)[room], 1234);
    expect(project.costEntries, isEmpty);
    expect(saves, 0);
    expect(tester.takeException(), isNull);
  });
}

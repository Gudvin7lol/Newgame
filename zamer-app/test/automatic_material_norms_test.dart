import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/work_board.dart';
import 'package:zamer_app/screens/estimate_screen.dart';
import 'package:zamer_app/services/estimate_service.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/procurement_service.dart';

FloorPlan _floor(String id) {
  final floor = FloorPlan(
    id: id,
    name: id,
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
  final meta = floor.roomMetas.single;
  meta.materials
    ..floorMode = 'tile'
    ..floorTile = true
    ..wallPlaster = false
    ..wallPutty = false
    ..wallPaint = false
    ..wallTile = false;
  meta.ceiling.finish = 'drywall';
  return floor;
}

WorkTask _task(FloorPlan floor, String code, double quantity, {bool review = false}) =>
    WorkTask(
      id: '${floor.id}-$code-${review ? "review" : "valid"}',
      floorId: floor.id,
      roomId: floor.roomMetas.single.id,
      operationCode: code,
      title: code,
      start: DateTime(2026, 12, 27),
      finish: DateTime(2026, 12, 27),
      unit: 'м²',
      quantity: quantity,
      hours: 2,
      needsQuantityReview: review,
    );

List<MaterialEstimate> _materials(MeasureProject project, FloorPlan floor,
        {Map<String, double>? norms}) =>
    EstimateService.roomMaterials(
        project, floor, GeometryService.roomFaces(floor).single,
        floor.roomMetas.single, norms: norms);

EstimateLine _line(ProjectEstimate estimate, String name) =>
    estimate.lines.singleWhere((line) => line.name == name);

void main() {
  test('selected work supplies room, floor, project and procurement before '
      'finance; shared packages are rounded once and not duplicated', () {
    final a = _floor('a');
    final b = _floor('b');
    final project = MeasureProject(id: 'p', name: 'Проект', floors: [a, b]);
    project.workBoard.tasks.addAll([
      _task(a, 'wall_primer', 30),
      _task(b, 'wall_primer', 30),
      _task(a, 'wall_waterproof', 4),
      _task(a, 'floor_waterproof', 6),
      _task(a, 'floor_waterproof', 100, review: true),
      _task(a, 'screed', 5),
    ]);
    final expected = <String, double>{
      'Грунтовка': 60 * .12,
      'Затирка': (GeometryService.roomFaces(a).single.areaM2 +
          GeometryService.roomFaces(b).single.areaM2) * .35,
      'Гидроизоляция': 10 * 1.5,
      'Сухая смесь для стяжки': 5 * 80,
      'Саморезы ГКЛ': (GeometryService.roomFaces(a).single.areaM2 +
          GeometryService.roomFaces(b).single.areaM2) * 20,
    };
    void verify() {
      final material = EstimateService.build(project);
      final purchase = EstimateService.buildPurchases(project);
      for (final name in expected.keys) {
        final room = <MaterialEstimate>[
          ..._materials(project, a).where((line) => line.name == name),
          ..._materials(project, b).where((line) => line.name == name),
        ];
        expect(room, isNotEmpty, reason: name);
        expect(room.length, lessThanOrEqualTo(2), reason: 'duplicate $name');
        final roomTotal = room.fold<double>(0, (n, line) => n + line.quantity);
        expect(roomTotal, closeTo(expected[name]!, 1e-8), reason: name);
        for (final floor in [a, b]) {
          final roomLines = _materials(project, floor)
              .where((line) => line.name == name).toList();
          final floorLines = EstimateService.build(project, onlyFloor: floor)
              .lines.where((line) => line.name == name).toList();
          expect(floorLines.length, roomLines.length);
          if (roomLines.isNotEmpty) {
            expect(roomLines.single.quantity,
                closeTo(floorLines.single.quantity, 1e-8));
            expect(roomLines.single.note, contains('Ориентировочная норма'));
          }
        }
        expect(_line(material, name).quantity, closeTo(roomTotal, 1e-8));
        expect(_line(material, name).detail, contains('ориентировочной норме'));
        final pack = _line(purchase, name);
        expect(pack.quantity, (roomTotal / room.first.packageSize! - 1e-9).ceil());
        expect(pack.detail, contains('ориентировочной норме'));
        expect(ProcurementService.coverage(project)
            .singleWhere((e) => e.line.key == pack.key).line.quantity,
            pack.quantity);
      }
      final primer = _line(purchase, 'Грунтовка');
      expect(primer.quantity, 1); // Not two separately rounded cans.
      expect(_materials(project, a).singleWhere((e) => e.name == 'Грунтовка').packages, 1);
      expect(_materials(project, b).singleWhere((e) => e.name == 'Грунтовка').packages, 1);
    }
    verify();
    expect(project.finance.containsKey('consumption'), isFalse);
    expect(project.unitPrices, isEmpty);
    // Saving unchanged norms from the finance editor does not change quantity.
    project.finance['consumption'] = EstimateService.consumption(project);
    verify();
    expect(project.unitPrices, isEmpty);
  });

  test('changing a norm preview never persists; saved zero excludes material, '
      'and actual procurement and payments survive geometry/norm recalculation', () {
    final floor = _floor('floor');
    final project = MeasureProject(
      id: 'p', name: 'Ремонт', floors: [floor],
      unitPrices: {'Ламинат / SPC|м²': 100},
    );
    project.workBoard.tasks.add(_task(floor, 'wall_primer', 30));
    final initial = _line(EstimateService.buildPurchases(project), 'Грунтовка');
    project.unitPrices[initial.key] = 2700;
    expect(initial.quantity, 1);
    expect(() => ProcurementService.record(project,
        estimateKey: initial.key, quantity: .5), throwsArgumentError);
    final purchase = ProcurementService.recordWithPayment(project,
        estimateKey: initial.key, quantity: 1, paidAmount: 2700);
    final savedPurchases = jsonEncode(project.materialPurchases.map((p) => p.toJson()).toList());
    final savedPayments = jsonEncode(project.costEntries.map((p) => p.toJson()).toList());

    final previewRoom = _materials(project, floor, norms: {'primer': .5});
    expect(previewRoom.singleWhere((line) => line.name == 'Грунтовка').quantity, 15);
    final preview = _line(EstimateService.buildPurchases(project,
        norms: {'primer': .5}), 'Грунтовка');
    expect(preview.quantity, 2);
    expect(preview.key, initial.key);
    expect(preview.unitPrice, 2700);
    expect(project.finance.containsKey('consumption'), isFalse);
    expect(_line(EstimateService.buildPurchases(project), 'Грунтовка').quantity, 1);
    expect(_line(EstimateService.buildPurchases(project, norms: {'primer': .5}),
        'Затирка').quantity,
        _line(EstimateService.buildPurchases(project), 'Затирка').quantity);

    project.finance['consumption'] = {'primer': .5, 'grout': 0.0};
    expect(_line(EstimateService.build(project), 'Грунтовка').quantity, 15);
    expect(_line(EstimateService.buildPurchases(project), 'Грунтовка').quantity, 2);
    expect(_materials(project, floor).any((line) => line.name == 'Затирка'), isFalse);
    expect(EstimateService.build(project).lines.any((line) => line.name == 'Затирка'), isFalse);
    expect(EstimateService.buildPurchases(project).lines.any((line) => line.name == 'Затирка'), isFalse);

    final remaining = ProcurementService.coverage(project)
        .singleWhere((entry) => entry.line.key == initial.key);
    expect(remaining.purchased, 1);
    expect(remaining.remaining, 1);
    expect(jsonEncode(project.materialPurchases.map((p) => p.toJson()).toList()), savedPurchases);
    expect(jsonEncode(project.costEntries.map((p) => p.toJson()).toList()), savedPayments);
    expect(ProcurementService.paidForPurchase(project, purchase.id), 2700);
    expect(project.unitPrices[initial.key], 2700);

    final restored = MeasureProject.fromJson(
        jsonDecode(jsonEncode(project.toJson())) as Map<String, dynamic>);
    final repeated = ProcurementService.coverage(restored)
        .singleWhere((entry) => entry.line.key == initial.key);
    expect(repeated.remaining, 1);
    expect(repeated.purchased, 1);
    expect(repeated.line.unitPrice, 2700);
    expect(EstimateService.build(restored).lines.any((line) => line.name == 'Затирка'), isFalse);
  });

  testWidgets('automatic estimate screen shows work-linked material with '
      'indicative norm before any finance configuration', (tester) async {
    tester.view.physicalSize = const Size(430, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor = _floor('floor');
    final project = MeasureProject(id: 'p', name: 'Ремонт', floors: [floor]);
    project.workBoard.tasks.add(_task(floor, 'wall_primer', 30));
    await tester.pumpWidget(MaterialApp(
        home: EstimateScreen(project: project, onChanged: () async {})));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Грунтовка'), 100);
    expect(find.text('Грунтовка'), findsOneWidget);
    expect(find.textContaining('Расход по ориентировочной норме'), findsWidgets);
    expect(find.textContaining('3.60 л'), findsOneWidget);
    expect(project.finance.containsKey('consumption'), isFalse);
    expect(project.unitPrices, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

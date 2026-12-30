import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/measure_plan_tool.dart';
import 'package:zamer_app/screens/plan_editor_production_screen.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/precision_plan.dart';
import 'package:zamer_app/widgets/cad_plan_painter.dart';

FloorPlan _branchedRoom({bool lockStart = false, double doorOffset = 1100}) {
  final floor = PrecisionPlan.preview(FloorPlan(id: 'f', name: 'Этаж'),
      PlanEdit.room, [0, 0, 4000, 3000, 100, 0]);
  final wall = floor.walls.first;
  final a = floor.nodeById(wall.startNodeId)!;
  final b = floor.nodeById(wall.endNodeId)!;
  wall.openings.add(WallOpening(id: 'door', type: OpeningType.door,
      widthMm: 900, heightMm: 2100, offsetFromStartMm: doorOffset));
  floor.nodes.addAll([
    PlanNode(id: 'extra-a', xMm: a.xMm, yMm: a.yMm-900),
    PlanNode(id: 'extra-b', xMm: b.xMm, yMm: b.yMm-900),
  ]);
  floor.walls.addAll([
    PlanWall(id: 'branch-a', startNodeId: a.id, endNodeId: 'extra-a'),
    PlanWall(id: 'branch-b', startNodeId: b.id, endNodeId: 'extra-b'),
  ]);
  if (lockStart) {
    floor.nodes.add(PlanNode(id: 'outside', xMm: a.xMm-1400, yMm: a.yMm-900));
    floor.walls.add(PlanWall(id: 'locked-a', startNodeId: 'extra-a',
        endNodeId: 'outside', lockLength: true));
  }
  GeometryService.syncRoomMetadata(floor);
  return floor;
}

void _verifyCentered(FloorPlan before, FloorPlan after, String wallId, double target) {
  final wall = before.wallById(wallId)!;
  final a = before.nodeById(wall.startNodeId)!;
  final b = before.nodeById(wall.endNodeId)!;
  final newA = after.nodeById(a.id)!;
  final newB = after.nodeById(b.id)!;
  expect(after.wallLengthMm(after.wallById(wallId)!), closeTo(target, 1e-8));
  expect((newA.xMm + newB.xMm)/2, closeTo((a.xMm+b.xMm)/2, 1e-8));
  expect((newA.yMm + newB.yMm)/2, closeTo((a.yMm+b.yMm)/2, 1e-8));
  final half = (target - before.wallLengthMm(wall))/2;
  expect(newA.xMm, closeTo(a.xMm-half, 1e-8));
  expect(newB.xMm, closeTo(b.xMm+half, 1e-8));
  expect(after.nodeById('extra-a')!.xMm,
      closeTo(before.nodeById('extra-a')!.xMm-half, 1e-8));
  expect(after.nodeById('extra-b')!.xMm,
      closeTo(before.nodeById('extra-b')!.xMm+half, 1e-8));
  // Both T joints remain attached by the original node/edge identity.
  expect(after.walls.map((w) => (w.id,w.startNodeId,w.endNodeId)).toList(),
      before.walls.map((w) => (w.id,w.startNodeId,w.endNodeId)).toList());
  expect(after.nodeDegree(a.id), 3);
  expect(after.nodeDegree(b.id), 3);
  expect(GeometryService.roomFaces(after).map((f) => f.key).toSet(),
      GeometryService.roomFaces(before).map((f) => f.key).toSet());
  // Re-anchoring a stretched wall keeps its existing opening in world space.
  expect(newA.xMm + after.wallById(wallId)!.openings.single.offsetFromStartMm,
      closeTo(a.xMm+wall.openings.single.offsetFromStartMm, 1e-8));
  expect(after.wallById(wallId)!.openings.single.id, 'door');
}

void main() {
  test('center resize moves both connected T branches and keeps exact axis center',
      () {
    final floor = _branchedRoom();
    final before = jsonEncode(floor.toJson());
    final wall = floor.walls.first;
    final target = floor.wallLengthMm(wall) + 200;
    final changed = PrecisionPlan.preview(floor, PlanEdit.centre, [target], wallId: wall.id);
    _verifyCentered(floor, changed, wall.id, target);
    expect(jsonEncode(floor.toJson()), before);
  });

  test('second half lock or clipped opening rejects the entire center edit',
      () {
    final locked = _branchedRoom(lockStart: true);
    final lockedBefore = jsonEncode(locked.toJson());
    expect(() => PrecisionPlan.preview(locked, PlanEdit.centre,
        [locked.wallLengthMm(locked.walls.first)+200], wallId: locked.walls.first.id),
        throwsA(isA<StateError>().having((e) => e.message, 'message',
          allOf(contains('сторона А'), contains('Зафиксирована длина')))));
    expect(jsonEncode(locked.toJson()), lockedBefore);

    final clipped = _branchedRoom(doorOffset: 50);
    final clippedBefore = jsonEncode(clipped.toJson());
    expect(() => PrecisionPlan.preview(clipped, PlanEdit.centre,
        [clipped.wallLengthMm(clipped.walls.first)-200], wallId: clipped.walls.first.id),
        throwsA(isA<StateError>().having((e) => e.message, 'message',
          allOf(contains('сторона А'), contains('Проём')))));
    expect(jsonEncode(clipped.toJson()), clippedBefore);
  });

  testWidgets('white CAD center length command previews both T joints and '
      'applies one safe transaction', (tester) async {
    tester.view.physicalSize = const Size(480, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor = _branchedRoom();
    final original = FloorPlan.fromJson(floor.toJson());
    final wallId = floor.walls.first.id;
    final target = floor.wallLengthMm(floor.walls.first)+200;
    final before = jsonEncode(floor.toJson());
    var saves = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: PlanEditorProductionScreen(
        nativeKitV2: true, livePlan: false, planTool: MeasurePlanTool.select,
        floor: floor, onChanged: () async { saves++; },
        onOpenObjects: () {}, onOpenReview: () {}, onOpenPlanGeometry: () {},
      ),
    )));
    await tester.pumpAndSettle();
    final viewer = find.byType(InteractiveViewer);
    final controller = tester.widget<InteractiveViewer>(viewer).transformationController!;
    final painter = tester.widget<CustomPaint>(
        find.byKey(const ValueKey('measure-shared-canvas'))).painter! as CadPlanPainter;
    final start = floor.nodeById(floor.walls.first.startNodeId)!;
    final point = painter.origin + Offset(start.xMm+550, start.yMm)*painter.mmToPx;
    await tester.tapAt(tester.getTopLeft(viewer) + MatrixUtils.transformPoint(controller.value,point));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('floating-wall-inspector')), findsNothing);
    await tester.tapAt(tester.getTopLeft(viewer) + MatrixUtils.transformPoint(controller.value,point));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Длина от центра'), 200,
      scrollable: find.descendant(of:find.byType(ListView),matching:find.byType(Scrollable)).last);
    await tester.tap(find.text('Длина от центра'));
    await tester.pumpAndSettle();
    final input = find.byType(TextFormField);
    expect(input, findsOneWidget);
    await tester.enterText(input, target.toStringAsFixed(0));
    await tester.pumpAndSettle();
    expect(find.textContaining('Центр закреплён. Каждый конец: 100.0 мм'),
        findsOneWidget);
    expect(find.textContaining('сложный стык'), findsNothing);
    expect(jsonEncode(floor.toJson()), before);
    expect(saves, 0);
    final apply = find.widgetWithText(FilledButton,'Применить построение');
    expect(tester.widget<FilledButton>(apply).onPressed, isNotNull);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    _verifyCentered(original, floor, wallId, target);
    expect(saves, 1);
    expect(tester.takeException(), isNull);
  });
}


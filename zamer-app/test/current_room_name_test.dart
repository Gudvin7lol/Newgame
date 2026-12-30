import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/cost_entry.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/work_board.dart';
import 'package:zamer_app/screens/budget_screen.dart';
import 'package:zamer_app/screens/measure_plan_tool.dart';
import 'package:zamer_app/screens/plan_editor_production_screen.dart';
import 'package:zamer_app/screens/works_screen.dart';
import 'package:zamer_app/services/budget_service.dart';
import 'package:zamer_app/services/floor_history.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/precision_plan.dart';
import 'package:zamer_app/services/project_financial_report_service.dart';
import 'package:zamer_app/widgets/cad_plan_painter.dart';

void main() {
  test('room identity is floor-scoped and legacy ambiguous names stay intact', () {
    final a = FloorPlan(id: 'a', name: 'Этаж 1', roomMetas: [
      RoomMeta(id: 'shared', faceKey: 'a-room', name: 'Кухня'),
    ]);
    final b = FloorPlan(id: 'b', name: 'Этаж 2', roomMetas: [
      RoomMeta(id: 'shared', faceKey: 'b-room', name: 'Спальня'),
    ]);
    final project = MeasureProject(id: 'p', name: 'Проект', floors: [a, b]);
    expect(project.roomDisplayName('a', 'shared', 'Старое'), 'Кухня');
    expect(project.roomDisplayName('b', 'shared', 'Старое'), 'Спальня');
    expect(project.roomDisplayName(null, 'shared', 'Старое'), 'Старое');
    expect(project.roomDisplayName('missing', 'shared', 'Старое'), 'Старое');
    expect(project.roomDisplayName('a', 'missing', 'Старое'), 'Старое');
    expect(project.roomDisplayName('a', null, 'Старое'), 'Старое');
    final task = WorkTask(id: 't', title: 'Работа', floorId: 'b',
        roomId: 'shared', roomName: 'Старое', start: DateTime(2026, 12, 1),
        finish: DateTime(2026, 12, 1), quantity: 1, unit: 'м²', hours: 1);
    project.workBoard.tasks.add(task);
    final linked = WorkIssue(id: 'i', title: 'Замечание', taskId: task.id,
        roomId: 'shared', roomName: 'Старое', createdAt: DateTime(2026, 12, 1));
    expect(project.issueRoomName(linked), 'Спальня');
    final ambiguous = WorkIssue(id: 'i2', title: 'Замечание', roomId: 'shared',
        roomName: 'Старое', createdAt: DateTime(2026, 12, 1));
    expect(project.issueRoomName(ambiguous), 'Старое');
    expect(task.roomName, 'Старое');
    expect(linked.roomName, 'Старое');
  });

  testWidgets('rename on white CAD immediately updates live work and budget '
      'labels and new reports; floor undo preserves payment and acceptance',
      (tester) async {
    tester.view.physicalSize = const Size(480, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor = PrecisionPlan.preview(FloorPlan(id: 'f', name: 'Этаж'),
        PlanEdit.room, [0, 0, 4000, 3000, 100, 0]);
    GeometryService.syncRoomMetadata(floor);
    final room = floor.roomMetas.single;
    room.name = 'Старая комната';
    final project = MeasureProject(id: 'p', name: 'Ремонт', floors: [floor]);
    final day = DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 2));
    final task = WorkTask(id: 'wall', title: 'Покраска стен',
        operationCode: 'wall_paint', floorId: floor.id, roomId: room.id,
        roomName: room.name, quantity: 10, done: 4, accepted: 4,
        hours: 8, unit: 'м²', start: day, finish: day);
    final issue = WorkIssue(id: 'issue', title: 'Проверить стену',
        roomId: room.id, roomName: room.name, createdAt: day);
    project.workBoard.tasks.add(task);
    project.workBoard.issues.add(issue);
    final payment = BudgetService.record(project, category: CostCategory.labor,
        description: 'Аванс · Старая комната', amount: 1500, taskId: task.id);
    final oldBoard = jsonEncode(project.workBoard.toJson());
    final oldPayment = jsonEncode(payment.toJson());
    final history = FloorHistory()..record(jsonEncode(floor.toJson()));
    FloorHistory.checkpoint(project, floor, history.current, 'До переименования');
    final oldRevision = jsonEncode(project.revisions.single.toJson());
    final savedReport = ProjectFinancialReportService.build(project);
    var saves = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: PlanEditorProductionScreen(
        nativeKitV2: true, livePlan: false, planTool: MeasurePlanTool.select,
        floor: floor, projectFloors: project.floors,
        projectWorkBoard: project.workBoard,
        onChanged: () async { saves++; history.record(jsonEncode(floor.toJson())); },
        onOpenObjects: () {}, onOpenReview: () {}, onOpenPlanGeometry: () {},
      ),
    )));
    await tester.pumpAndSettle();
    final viewer = find.byType(InteractiveViewer);
    final controller = tester.widget<InteractiveViewer>(viewer).transformationController!;
    final painter = tester.widget<CustomPaint>(
        find.byKey(const ValueKey('measure-shared-canvas'))).painter! as CadPlanPainter;
    expect(painter.blueprint, isTrue);
    final face = GeometryService.roomFaces(floor).single;
    final scenePoint = painter.origin + Offset(face.centroid.x, face.centroid.y) *
        painter.mmToPx;
    await tester.tapAt(tester.getTopLeft(viewer) +
        MatrixUtils.transformPoint(controller.value, scenePoint));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('room-edit-name')),findsNothing);
    await tester.tapAt(tester.getTopLeft(viewer) +
        MatrixUtils.transformPoint(controller.value, scenePoint));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('room-edit-name')), 'Кабинет');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(floor.roomMetas.single.id, room.id);
    expect(floor.roomMetas.single.name, 'Кабинет');
    expect(project.workRoomName(task), 'Кабинет');
    expect(project.issueRoomName(issue), 'Кабинет');
    expect(saves, 1);
    expect(history.length, 2);

    await tester.pumpWidget(MaterialApp(home: WorksScreen(
      project: project, floorId: floor.id, embedded: true,
      onChanged: () async {},
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('works-group-Стены')));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('work-row-wall'));
    expect(find.descendant(of: row, matching: find.textContaining('Кабинет')),
        findsOneWidget);
    expect(find.descendant(of: row, matching: find.textContaining('Старая комната')),
        findsNothing);

    await tester.pumpWidget(MaterialApp(home: BudgetScreen(
      project: project, onChanged: () async {},
    )));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Задать расценки принятых работ'));
    await tester.pumpAndSettle();
    expect(find.text('Покраска стен · Кабинет'), findsOneWidget);
    expect(find.text('Покраска стен · Старая комната'), findsNothing);
    final current = ProjectFinancialReportService.build(project).works.single;
    expect(current.roomName, 'Кабинет');
    expect(current.taskId, task.id);
    expect(current.planned, 10);
    expect(current.accepted, 4);
    expect(current.paid, 1500);
    expect(savedReport.works.single.roomName, 'Старая комната');
    expect(jsonEncode(project.workBoard.toJson()), oldBoard);
    expect(jsonEncode(project.costEntries.single.toJson()), oldPayment);
    expect(jsonEncode(project.revisions.single.toJson()), oldRevision);

    // Recovered project uses the same FloorHistory.travel + restoreFrom
    // transaction; no auxiliary rename cache needs to be rewound.
    floor.restoreFrom(FloorPlan.fromJson(jsonDecode(history.travel(-1)!) as Map<String, dynamic>));
    expect(project.workRoomName(task), 'Старая комната');
    expect(project.issueRoomName(issue), 'Старая комната');
    expect(ProjectFinancialReportService.build(project).works.single.roomName,
        'Старая комната');
    floor.restoreFrom(FloorPlan.fromJson(jsonDecode(history.travel(1)!) as Map<String, dynamic>));
    expect(project.workRoomName(task), 'Кабинет');
    expect(jsonEncode(project.workBoard.toJson()), oldBoard);
    expect(jsonEncode(project.costEntries.single.toJson()), oldPayment);
    expect(tester.takeException(), isNull);
  });
}


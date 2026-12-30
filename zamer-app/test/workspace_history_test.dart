import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/design_system/zamer_master_theme.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/finance_screen.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'package:zamer_app/screens/estimate_screen.dart';
import 'package:zamer_app/screens/floor_3d_screen.dart';
import 'package:zamer_app/screens/layered_elevations_screen.dart';
import 'package:zamer_app/screens/master_equipment_screen.dart';
import 'package:zamer_app/screens/measure_floor_plan_layer_screen.dart';
import 'package:zamer_app/screens/procurement_screen.dart';
import 'package:zamer_app/screens/recovered_project_workspace_screen.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/plan_viewport_link.dart';
import 'package:zamer_app/widgets/recovered_workspace_navigation.dart';
import 'package:zamer_app/widgets/workspace_master_header.dart';
import 'package:zamer_app/widgets/zamer_ui_kit_v2.dart';

Future<MeasureProject> openWorkspace(
  WidgetTester tester, {
  bool empty = false,
  double width = 390,
  VoidCallback? save,
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final floor = FloorPlan(id: 'f', name: 'Этаж 1');
  if (!empty) {
    floor.nodes.addAll([
      PlanNode(id: 'a', xMm: 0, yMm: 0),
      PlanNode(id: 'b', xMm: 3000, yMm: 0),
      PlanNode(id: 'c', xMm: 3000, yMm: 3000),
      PlanNode(id: 'd', xMm: 0, yMm: 3000),
    ]);
    floor.walls.addAll([
      PlanWall(id: 'ab', startNodeId: 'a', endNodeId: 'b'),
      PlanWall(id: 'bc', startNodeId: 'b', endNodeId: 'c'),
      PlanWall(id: 'cd', startNodeId: 'c', endNodeId: 'd'),
      PlanWall(id: 'da', startNodeId: 'd', endNodeId: 'a'),
    ]);
    GeometryService.syncRoomMetadata(floor);
  }
  final project = MeasureProject(id: 'p', name: 'Квартира', floors: [floor]);
  await tester.pumpWidget(
    MaterialApp(
      theme: ZamerMasterTheme.dark,
      home: RecoveredProjectWorkspaceScreen(
        project: project,
        floor: floor,
        onChanged: () async {
          save?.call();
        },
      ),
    ),
  );
  await tester.pumpAndSettle();
  return project;
}

Finder byKey(String value) => find.byKey(ValueKey(value));
Finder nav(String title) => find.descendant(
  of: find.byType(ZRecoveredWorkspacePrimaryNav),
  matching: find.text(title),
);
Finder header(String title) => find.descendant(
  of: find.byType(ZWorkspaceHeader),
  matching: find.byTooltip(title),
);
Future<void> tap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

// The painted fan receives taps. The captions themselves ignore pointers.
Future<void> tapSector(WidgetTester tester, String label) async {
  await tester.tapAt(tester.getCenter(find.text(label)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Object view uses gestures and a single fan for camera controls',(t) async {
    await openWorkspace(t,width:360);
    await tap(t,byKey('kit-v2-domain-2'));
    await tap(t,byKey('fan-expand'));
    expect(byKey('fan-item-fit'),findsOneWidget);
    expect(byKey('fan-item-projection'),findsOneWidget);
    expect(find.byIcon(Icons.remove_rounded).hitTestable(),findsNothing);
    await tap(t,byKey('fan-item-fit'));
    expect(t.takeException(),isNull);
  });

  testWidgets('P18 rotates from the fan and supports undo/redo across layers', (
    tester,
  ) async {
    var writes = 0;
    final floor = (await openWorkspace(
      tester,
      save: () => writes++,
    )).floors.first;
    double angle() => floor.roomMetas.single.materials.floorDirectionDeg;
    final original = angle();
    await tap(tester, byKey('kit-v2-domain-1'));
    await tap(tester, byKey('fan-expand'));
    await tapSector(tester, 'Направление');
    expect(angle(), (original + 90) % 360);
    await tap(tester, byKey('kit-v2-domain-0'));
    await tap(tester, header('Отменить'));
    expect(angle(), original);
    await tap(tester, header('Повторить'));
    expect(angle(), (original + 90) % 360);
    expect(writes, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('P18 start point picks one position, then disarms', (
    tester,
  ) async {
    final floor = (await openWorkspace(tester)).floors.first;
    await tap(tester, byKey('kit-v2-domain-1'));
    expect(find.byTooltip('Вписать план'),findsNothing);
    await tap(tester,byKey('fan-expand'));
    await tap(tester,byKey('fan-next-arc'));
    await tap(tester,byKey('fan-item-fit'));
    await tap(tester, byKey('fan-expand'));
    await tapSector(tester, 'Старт');
    expect(tester.widget<ZamerKitFan>(find.byType(ZamerKitFan)).selectedCommand, 'start');
    final viewer = find.descendant(
      of: find.byType(MeasureFloorPlanLayerScreen),
      matching: find.byType(InteractiveViewer),
    );
    await tester.tapAt(tester.getCenter(viewer));
    await tester.pumpAndSettle();
    final saved = FloorPlan.fromJson(floor.toJson()).roomMetas.single.materials;
    expect(saved.floorLayoutStartXMm, closeTo(1500, 1));
    expect(saved.floorLayoutStartYMm, closeTo(1500, 1));
    expect(
      tester.widget<ZamerKitFan>(find.byType(ZamerKitFan)).selectedCommand,
      'select',
    );
    await tapSector(tester, 'Старт');
    await tap(tester, byKey('kit-v2-domain-0'));
    await tap(tester, byKey('kit-v2-domain-1'));
    expect(tester.widget<ZamerKitFan>(find.byType(ZamerKitFan)).selectedCommand, 'select');
  });

  testWidgets('CAD drag and exact phase edit stay on the same plan and undo separately',(t)async{
    final floor=(await openWorkspace(t)).floors.first;
    await tap(t,byKey('kit-v2-domain-1'));
    final canvas=byKey('floor-interaction');
    final before=t.element(canvas);
    await tap(t,byKey('fan-expand'));
    await tap(t,byKey('fan-item-shift'));
    expect(t.widget<ZamerKitFan>(find.byType(ZamerKitFan)).selectedCommand,'shift');
    await t.dragFrom(t.getCenter(canvas),const Offset(64,20));
    await t.pumpAndSettle();
    final dragged=floor.roomMetas.single.materials.laminateOffsetXMm;
    expect(dragged,greaterThan(0));
    await tap(t,byKey('fan-expand'));
    await tap(t,byKey('fan-item-exact'));
    await t.enterText(byKey('Сдвиг X, мм'),'213,5');
    final save=find.descendant(of:byKey('floor-properties'),matching:find.text('Сохранить'));
    await t.ensureVisible(save);
    await tap(t,save);
    expect(t.element(canvas),same(before));
    expect(floor.roomMetas.single.materials.laminateOffsetXMm,closeTo(213.5,.001));
    await tap(t,header('Отменить'));
    expect(floor.roomMetas.single.materials.laminateOffsetXMm,closeTo(dragged,.001));
    await tap(t,header('Отменить'));
    expect(floor.roomMetas.single.materials.laminateOffsetXMm,0);
  });

  testWidgets('P18 empty floor never reports a successful rotation', (
    tester,
  ) async {
    var saves = 0;
    await openWorkspace(tester, empty: true, save: () => saves++);
    await tap(tester, byKey('kit-v2-domain-1'));
    await tap(tester, byKey('fan-expand'));
    await tapSector(tester, 'Направление');
    expect(find.text('Сначала замкни контур помещения'), findsOneWidget);
    expect(saves, 0);
  });

  testWidgets(
    'P18 resumes electrical layer and viewport after elevations and 3D',
    (tester) async {
      await openWorkspace(tester, width: 360);
      await tap(tester, byKey('kit-v2-domain-3'));
      final tabs = byKey('electrical-three-modes');
      expect(find.text('Электрика'), findsOneWidget);
      final gap =
          tester.getTopLeft(tabs).dy -
          tester.getBottomLeft(byKey('kit-v2-domain-3')).dy;
      expect(gap, lessThan(24));
      const camera = PlanViewportSnapshot(
        centerXMm: 1040,
        centerYMm: 1770,
        pixelsPerMm: .16,
      );
      ElectricalScreen editor() =>
          tester.widget<ElectricalScreen>(find.byType(ElectricalScreen));
      editor().sharedViewport!.value = camera;
      for (final (label, screen) in [
        ('Развёртки', LayeredElevationsScreen),
        ('3D', Floor3DScreen),
      ]) {
        await tap(tester, nav(label));
        expect(find.byType(screen), findsOneWidget);
        await tap(tester, nav('Замер'));
        expect(tabs, findsOneWidget);
        expect(editor().sharedViewport!.value!.nearlyEquals(camera), isTrue);
        expect(editor().requestedMode, ElectricalMode.select);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets('P18 furniture catalog can be reopened after cancel', (
    tester,
  ) async {
    final project = await openWorkspace(tester);
    await tap(tester, byKey('kit-v2-domain-2'));
    for (var attempt = 0; attempt < 2; attempt++) {
      expect(byKey('kit-v2-tasks'), findsNothing);
      expect(byKey('fan-item-catalog').hitTestable(),findsOneWidget);
      await tap(tester, byKey('fan-item-catalog'));
      expect(find.byType(MasterEquipmentScreen), findsOneWidget);
      final page=find.byType(MasterEquipmentScreen);
      expect(tester.getSize(page),tester.view.physicalSize/tester.view.devicePixelRatio);
      if(attempt==0){
        await tester.timedDragFrom(const Offset(2,340),const Offset(345,0),const Duration(milliseconds:340));
      }else{
        await tester.tap(find.byType(BackButton).first);
      }
      await tester.pumpAndSettle();
      expect(find.byType(MasterEquipmentScreen), findsNothing);
    }
    expect(project.floors.first.planObjects, isEmpty);
  });

  testWidgets(
    'P18 project shortcuts open the same project and return to the plan',
    (tester) async {
      final project = await openWorkspace(tester, width: 360);
      for (final (label, type) in [
        ('Смета', EstimateScreen),
        ('Закупки', ProcurementScreen),
        ('Финансы', FinanceScreen),
      ]) {
        await tap(tester, header('Действия проекта'));
        await tap(tester, find.widgetWithText(OutlinedButton, label));
        final page = tester.widget(find.byType(type));
        expect(switch (page) {
          EstimateScreen p => p.project,
          ProcurementScreen p => p.project,
          FinanceScreen p => p.project,
          _ => null,
        }, same(project));
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(byKey('kit-v2-domain-0'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );
}

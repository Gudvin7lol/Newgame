import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zamer_app/application/workspace_session.dart';
import 'package:zamer_app/design_system/zamer_master_theme.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/layouts_screen.dart';
import 'package:zamer_app/screens/production_home_screen.dart';
import 'package:zamer_app/screens/recovered_project_workspace_screen.dart';
import 'package:zamer_app/services/demo_project_factory.dart';
import 'package:zamer_app/services/estimate_service.dart';
import 'package:zamer_app/services/floor_finish.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/layout_service.dart';
import 'package:zamer_app/services/material_catalog.dart';
import 'package:zamer_app/services/project_store.dart';
import 'package:zamer_app/services/workspace_resume.dart';
import 'package:zamer_app/widgets/floor_finish_plan_overlay.dart';
import 'package:zamer_app/widgets/zamer_ui_kit_v2.dart';

import 'floor_estimate_scope_test.dart' show twoFloors;
import 'workspace_history_test.dart'
    show openWorkspace, tap, byKey, header, nav;

Future<void> floorAction(WidgetTester t, String command) async {
  await tap(t, byKey('fan-expand'));
  await tap(t, byKey('fan-item-$command'));
}

Future<void> chooseTile(WidgetTester t) async {
  await floorAction(t,'cover');
  await tap(t,find.text('Плитка').first);
  final tile = byKey('floor-finish-tile-light-stone');
  await t.dragUntilVisible(tile,byKey('floor-finishes-true'),const Offset(0,-170));
  await t.pumpAndSettle();
  await tap(t,tile);
}

Future<void> home(WidgetTester t) async {
  t.view.physicalSize = const Size(390, 844);
  t.view.devicePixelRatio = 1;
  addTearDown(t.view.resetPhysicalSize);
  addTearDown(t.view.resetDevicePixelRatio);
  await t.pumpWidget(
    MaterialApp(
      theme: ZamerMasterTheme.dark,
      home: const ProductionHomeScreen(),
    ),
  );
  await t.pumpAndSettle();
  final continueButton = find.byKey(const ValueKey('home-continue-project'));
  expect(continueButton, findsOneWidget);
  expect(find.descendant(of: continueButton, matching: find.text('Продолжить работу')), findsOneWidget);
  await tap(t, continueButton);
}

void main() {
  test(
    'One finish choice controls the image, linked layout and quantities',
    () {
      final project = twoFloors();
      final floor = project.floors.last;
      final meta = floor.roomMetas.single;
      final face = GeometryService.roomFaces(floor).single;
      final s = meta.materials;
      List<String> lines() => EstimateService.roomMaterials(
        project,
        floor,
        face,
        meta,
      ).map((i) => i.name).toList();
      FloorFinish.choose(s, 'tile-dark');
      expect(s.floorTile, isTrue);
      expect(lines(), contains('Плитка на пол'));
      expect(lines(), isNot(contains('Подложка')));
      FloorFinish.setMode(s, 'tile');
      expect(s.floorMaterialId, 'tile-dark');
      final linked = RoomMaterialSettings();
      LayoutService.copyFloorPattern(s, linked);
      expect(linked.floorMaterialId, 'tile-dark');
      FloorFinish.setMode(s, 'laminate');
      expect(MaterialCatalog.byId(s.floorMaterialId).category, 'Пол');
      expect(lines(), contains('Подложка'));
      expect(lines(), isNot(contains('Плитка на пол')));
      s.underlayMode = 'sheet';
      final underlay = EstimateService.roomMaterials(
        project,
        floor,
        face,
        meta,
      ).singleWhere((item) => item.name == 'Подложка');
      expect(underlay.packageLabel, 'лист.');
      expect(underlay.packageSize, .5);
      expect(underlay.packages, (underlay.quantity / .5).ceil());
      FloorFinish.setMode(s, 'none');
      expect(lines(), isNot(contains('Ламинат / SPC')));
      expect(lines(), isNot(contains('Плитка на пол')));
    },
  );

  test(
    'Backup survives unchanged saves and queued reads see latest edit',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = ProjectStore();
      final prefs = await SharedPreferences.getInstance();
      final project = twoFloors();
      await store.save([project]);
      final first = prefs.getString('zamer_projects_v3');
      project.name = 'Правка';
      final write = store.save([project]);
      project.name = 'Следующая';
      final read = await store.load();
      await write;
      expect(read.single.name, 'Правка');
      await store.save(read);
      expect(prefs.getString('zamer_projects_v3_backup'), first);
    },
  );

  test(
    'Per-project floor fallback, different layers, forget and prefix isolation',
    () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final a = WorkspaceResume(prefs, 'p');
      final b = WorkspaceResume(prefs, 'p.extra');
      final floors = twoFloors().floors;
      await a.remember(floors.first.id, WorkspaceDomain.objects);
      await a.remember('upper', WorkspaceDomain.electrical);
      await b.remember('upper', WorkspaceDomain.floor);
      expect(a.floor(floors), floors.last);
      expect(a.floor([floors.first]), floors.first);
      expect(a.domain(floors.first.id), WorkspaceDomain.objects);
      await WorkspaceResume.clear(prefs, projectId: 'p');
      expect(a.domain('upper'), WorkspaceDomain.plan);
      expect(b.domain('upper'), WorkspaceDomain.floor);
      await WorkspaceResume.clear(prefs);
      expect(b.domain('upper'), WorkspaceDomain.plan);
    },
  );

  testWidgets(
    'Floor summary opens repeatedly, estimates and layout follow selection',
    (t) async {
      final project = await openWorkspace(t, width: 360);
      final floor = project.floors.single;
      await tap(t, byKey('kit-v2-domain-1'));
      await floorAction(t,'cover');
      final wood = MaterialCatalog.forCategory('Пол').first;
      await tap(t, byKey('floor-finish-${wood.id}'));
      expect(floor.roomMetas.single.materials.floorMaterialId, wood.id);
      await tap(t, header('Отменить'));

      for (var i = 0; i < 2; i++) {
        await floorAction(t,'plinth');
        expect(find.textContaining('Дверные проёмы'), findsOneWidget);
        expect(find.textContaining('С запасом 5%'), findsOneWidget);
        await tap(t,byKey('fan-quick-select'));
        expect(byKey('floor-quantity-inline'),findsNothing);
      }
      await floorAction(t,'underlay');
      expect(find.byType(LayoutsScreen),findsNothing);
      expect(byKey('floor-quantity-inline'),findsOneWidget);
      final overlay=find.byWidgetPredicate((w)=>w is CustomPaint && w.painter is FloorFinishPlanOverlayPainter);
      final painter=t.widget<CustomPaint>(overlay).painter as FloorFinishPlanOverlayPainter;
      expect(painter.underlay,isTrue);
      expect(painter.selectedFaceKey,GeometryService.roomFaces(floor).single.key);
      await tap(t,byKey('fan-quick-select'));
      await chooseTile(t);
      expect(
        floor.roomMetas.single.materials.floorMaterialId,
        'tile-light-stone',
      );
      await floorAction(t,'underlay');
      expect(
        find.textContaining('Подложка в смету не включена'),
        findsOneWidget,
      );
      await t.pump(const Duration(seconds:2));
      await tap(t, header('Отменить'));
      expect(floor.roomMetas.single.materials.floorMaterialId, 'oak-natural');
    },
  );

  testWidgets(
    'Failed write shows retry without rolling back edit or losing undo',
    (t) async {
      var fail = true;
      var writes = 0;
      final p = await openWorkspace(
        t,
        save: () {
          writes++;
          if (fail) throw StateError('storage unavailable');
        },
      );
      final floor = p.floors.first;
      await tap(t, byKey('kit-v2-domain-1'));
      await chooseTile(t);
      expect(find.text('Изменения не сохранены'), findsOneWidget);
      expect(floor.roomMetas.single.materials.floorTile, isTrue);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(find.text('Выйти без сохранения?'), findsOneWidget);
      await tap(t, find.text('Остаться'));
      fail = false;
      await tap(t, find.text('Повторить'));
      expect(writes, 2);
      expect(find.text('Изменения не сохранены'), findsNothing);
      await tap(t, header('Отменить'));
      expect(floor.roomMetas.single.materials.floorTile, isFalse);
    },
  );

  testWidgets(
    'Cold start from home restores upper floor and layer without armed placement',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'zamer.home.show_demo_project': false,
      });
      await ProjectStore().save([twoFloors()]);
      await home(t);
      await tap(t, header('Действия проекта'));
      await t.ensureVisible(find.text('Этажи'));
      await tap(t, find.text('Этажи'));
      await tap(t, find.text('Верхний этаж').last);
      await tap(t, byKey('kit-v2-domain-1'));
      await tap(t, byKey('fan-item-start'));
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      await home(t);
      final page = t.widget<RecoveredProjectWorkspaceScreen>(
        find.byType(RecoveredProjectWorkspaceScreen),
      );
      expect(page.floor.id, 'upper');
      expect(byKey('fan-item-start'), findsOneWidget);
      expect(t.widget<ZamerKitFan>(find.byType(ZamerKitFan)).selectedCommand,'select');
    },
  );

  testWidgets(
    'Home opens read-only, preserves demo edits, respects switch and focuses conflict',
    (t) async {
      SharedPreferences.setMockInitialValues({
        'zamer.home.remember_last_project': false,
      });
      final p = DemoProjectFactory.create();
      p.floors.first.name = 'Мой этаж';
      await ProjectStore().save([p]);
      final prefs = await SharedPreferences.getInstance();
      await WorkspaceResume(
        prefs,
        p.id,
      ).remember(p.floors.first.id, WorkspaceDomain.floor);
      final before = prefs.getString('zamer_projects_v3');
      await home(t);
      final page = t.widget<RecoveredProjectWorkspaceScreen>(
        find.byType(RecoveredProjectWorkspaceScreen),
      );
      expect(page.floor.name, 'Мой этаж');
      expect(page.resume, isNull);
      expect(prefs.getString('zamer_projects_v3'), before);
      await tap(t, byKey('kit-v2-domain-2'));
      await tap(t,byKey('fan-expand'));
      await tap(t,byKey('fan-item-issues'));
      expect(byKey('floating-object-inspector'), findsNothing);
      await tap(t,byKey('fan-expand'));
      await tap(t,byKey('fan-item-properties'));
      expect(find.text('Подпись'), findsOneWidget);
      expect(find.text('Коллизии и проходы'), findsNothing);
    },
  );

  testWidgets(
    'Landscape keeps the floor drawing and elevations beside controls',
    (t) async {
      final project = await openWorkspace(t);
      t.view.physicalSize = const Size(844, 390);
      await t.pumpAndSettle();
      await tap(t, byKey('kit-v2-domain-1'));
      await floorAction(t,'exact');
      expect(byKey('floor-properties'), findsOneWidget);
      expect(find.byType(LayoutsScreen), findsNothing);
      expect(byKey('floor-interaction'), findsOneWidget);
      await t.enterText(byKey('Сдвиг X, мм'), '147');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(byKey('floor-properties'), findsNothing);
      expect(byKey('floor-interaction'), findsOneWidget);
      expect(project.floors.single.roomMetas.single.materials.laminateOffsetXMm, 0);
      await tap(t, nav('Развёртки'));
      expect(byKey('drawing-side-controls'), findsOneWidget);
    },
  );
}

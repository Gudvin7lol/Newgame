import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zamer_app/design_system/zamer_master_theme.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/materials_screen.dart';
import 'package:zamer_app/screens/production_home_screen.dart';
import 'package:zamer_app/services/estimate_service.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/project_store.dart';

import 'wall_opening_measurement_test.dart' show bathroom, quantity;

MeasureProject twoFloors() {
  final project = bathroom();
  final first = project.floors.single;
  first.name = 'Нижний этаж';
  first.roomMetas.single.materials
    ..floorMode = 'tile'
    ..floorTile = true
    ..wallTile = true;
  final upper = FloorPlan.fromJson({
    ...first.toJson(),
    'id': 'upper',
    'name': 'Верхний этаж',
  });
  for (final node in upper.nodes) {
    if (node.xMm > 0) node.xMm = 3100;
    if (node.yMm > 0) node.yMm = 4100;
  }
  upper.roomMetas.single.materials
    ..wallTile = false
    ..floorTile = false
    ..floorMode = 'laminate';
  project.floors.add(upper);
  return project;
}

void main() {
  test(
    'floor estimates exclude other floors, project totals stay complete',
    () {
      final project = twoFloors();
      final lower = project.floors.first;
      final upper = project.floors.last;
      project.workRates['Установка двери|шт.'] = 900;
      final lowerWork = EstimateService.buildWork(project, onlyFloor: lower);
      expect(lowerWork.lines.any((e) => e.name == 'Укладка ламината'), isFalse);
      expect(quantity(lowerWork, 'Укладка плитки стен'), closeTo(19.584, 1e-8));
      expect(lowerWork.pricedTotal, 900);
      expect(
        quantity(
          EstimateService.buildWork(project, onlyFloor: upper),
          'Укладка ламината',
        ),
        12,
      );
      expect(EstimateService.buildWork(project).pricedTotal, 1800);
      final lowerItems = EstimateService.build(project, onlyFloor: lower);
      expect(lowerItems.lines.any((e) => e.name == 'Ламинат / SPC'), isFalse);
      expect(
        quantity(EstimateService.build(project), 'Ламинат / SPC'),
        closeTo(12 * 1.08, 1e-8),
      );
      final room = EstimateService.roomMaterials(
        project,
        lower,
        GeometryService.roomFaces(lower).single,
        lower.roomMetas.single,
      );
      final tile = room.singleWhere((e) => e.name == 'Плитка на стены');
      expect(tile.quantity, closeTo(quantity(lowerItems, tile.name), 1e-8));
      expect(tile.packages, 15);
    },
  );
  testWidgets('room detail respects partial wall tile height', (tester) async {
    final project = twoFloors();
    await tester.pumpWidget(
      MaterialApp(
        theme: ZamerMasterTheme.dark,
        home: Scaffold(
          body: MaterialsScreen(
            project: project,
            floor: project.floors.first,
            onChanged: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Плитка на стены'),
      170,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('15 кор.'), findsOneWidget);
    expect(find.text('21.54 м²'), findsOneWidget);
  });
  testWidgets('multi-floor PDF selection is explicit and cancellable', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    SharedPreferences.setMockInitialValues({
      'zamer.home.show_demo_project': false,
    });
    await ProjectStore().save([twoFloors()]);
    await tester.pumpWidget(
      MaterialApp(
        theme: ZamerMasterTheme.dark,
        home: const ProductionHomeScreen(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Действия проекта').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('PDF этажа'));
    await tester.pumpAndSettle();
    expect(find.text('Нижний этаж'), findsOneWidget);
    expect(find.text('Верхний этаж'), findsOneWidget);
    await tester.tapAt(const Offset(35, 58));
    await tester.pumpAndSettle();
    expect(find.text('Верхний этаж'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

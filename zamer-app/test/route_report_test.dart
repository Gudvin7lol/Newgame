import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/design_system/zamer_graphics_selector.dart';
import 'package:zamer_app/design_system/zamer_master_page_header.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/models/electrical_network.dart';
import 'package:zamer_app/services/electrical_cable_journal_service.dart';
import 'package:zamer_app/services/report_service.dart';
import 'electrical_cable_journal_p4_test.dart' show journalFixture;
import 'workspace_history_test.dart' show openWorkspace, nav, tap;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('two cables sharing one path and an invalid path stay distinct', () {
    final floor = journalFixture();
    final network = floor.electricalNetwork!;
    network.cables.add(
      ElectricalCableRecord(
        id: 'shared',
        circuitId: 'g2',
        fromPointId: 's',
        toPointId: 'j',
        route3dId: 'r1',
      ),
    );
    final journal = ElectricalCableJournalService.create(floor);
    expect(journal.routedPathIds, {'r1'});
    expect(journal.totals.routedCount, 2);
    expect(journal.totals.unknownRouteCount, 1);
    expect(journal.totals.invalidRouteCount, 1);
    expect(journal.totals.unknownReserveCount, 1);
    expect(journal.totals.knownGeometricMm, 2000);
    expect(journal.totals.complete, isFalse);
  });

  test(
    'physical journal is paginated, legacy lines have no journal rows',
    () async {
      final floor = journalFixture();
      final project = MeasureProject(id: 'p', name: 'Проект', floors: [floor]);
      Future<int> pages() async {
        final bytes = await ReportService.buildFloorPdf(project, floor);
        return RegExp(
          r'/Type\s*/Page\b',
        ).allMatches(latin1.decode(bytes)).length;
      }

      final network = floor.electricalNetwork!;
      floor.electricalNetwork = null;
      final initial = await pages();
      floor.electricalNetwork = network;
      expect(await pages(), initial + 1);
      for (var i = 0; i < 9; i++) {
        network.cables.add(
          ElectricalCableRecord(
            id: 'row-$i',
            circuitId: 'g2',
            fromPointId: 's',
            toPointId: 'j',
          ),
        );
      }
      expect(await pages(), initial + 2);
    },
  );

  testWidgets(
    'embedded 3D leaves graphics and camera controls clear at 360 dp',
    (tester) async {
      await openWorkspace(tester, width: 360);
      await tap(tester, nav('3D'));
      expect(find.byType(ZMasterPageHeader), findsNothing);
      expect(find.byType(ZGraphicsModeSelector), findsNothing);
      await tap(tester, find.byTooltip('Показать режим графики'));
      expect(find.byType(ZGraphicsModeSelector), findsOneWidget);
      final selector = tester.getRect(find.byType(ZGraphicsModeSelector));
      final reset = tester.getRect(find.byTooltip('Сбросить вид'));
      expect(selector.overlaps(reset), false);
      expect(find.text('Performance').hitTestable(), findsOneWidget);
      await tap(tester, find.text('Performance'));
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('CAD opens first and shares its canvas with the realistic view',
      (tester) async {
    await openWorkspace(tester, width: 360);
    final toggle = find.byKey(const ValueKey('cashmere-live-plan-toggle'));
    final scene = find.byKey(const ValueKey('cashmere-live-plan-scene'));
    final canvas = find.byKey(const ValueKey('measure-shared-canvas'));
    expect(toggle, findsOneWidget);
    expect(scene, findsNothing);
    expect(find.text('CAD · мм'), findsOneWidget);
    expect(canvas, findsOneWidget);
    await tap(tester, toggle);
    expect(scene, findsOneWidget);
    expect(canvas, findsOneWidget);
    await tap(tester, toggle);
    expect(scene, findsNothing);
    expect(find.text('CAD · мм'), findsOneWidget);
    expect(canvas, findsOneWidget);
    await tap(tester, toggle);
    expect(scene, findsOneWidget);
    expect(canvas, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

}

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:zamer_app/design_system/zamer_electric_glass.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/design_system/zamer_master_theme.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'package:zamer_app/services/electrical_datum_assignment_service.dart';
import 'package:zamer_app/services/electrical_dimension_edit.dart';
import 'package:zamer_app/services/electrical_mounting_service.dart';
import 'package:zamer_app/services/electrical_plan_dimension.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'electrical_mounting_test.dart' show mountingFixture, dimension;
import 'electrical_assigned_datums_p10_test.dart' show assignmentFixture, finishStart;

void main() {
  test('finished reference takes precedence over axis; stale data is explicit', () {
    final f = assignmentFixture();
    final point = f.electricalPoints.first;
    ElectricalDatumAssignmentService.apply(f, point.id,
      ElectricalDatumAssignmentService.prepare(f, point.id, 'w', 1, finishStart));
    final d = ElectricalPlanDimension.resolve(f, point)!;
    expect(d.finished, isTrue);
    expect(d.distanceMm, 572);
    expect(d.base, const Offset(1922, 262));
    expect(d.center, const Offset(1350, 262));
    expect(d.heightMm, 300);
    point.xMm += 10;
    expect(ElectricalPlanDimension.resolve(f, point)!.problem, isNotNull);
  });

  test('editing a finished size preserves base and validates without mutating', () {
    final f = assignmentFixture();
    final point = f.electricalPoints.first;
    ElectricalDatumAssignmentService.apply(f, point.id,
      ElectricalDatumAssignmentService.prepare(f, point.id, 'w', 1, finishStart));
    final before = jsonEncode(f.toJson());
    final next = ElectricalDimensionEdit.propose(f, point, finishStart, -600);
    expect(next.xMm, 1322);
    expect(next.datumAssignment!.fromDatumMm, -600);
    expect(next.heightMm, 300);
    final raised = ElectricalDimensionEdit.propose(f, point, finishStart, -572, heightMm: 600);
    expect(raised.xMm, point.xMm);
    expect(raised.heightMm, 600);
    expect(raised.datumAssignment!.pointHeightMm, 600);
    expect(jsonEncode(f.toJson()), before);
    expect(() => ElectricalDimensionEdit.propose(f, point, finishStart, 100), throwsFormatException);
    expect(jsonEncode(f.toJson()), before);
  });

  test('axis references A/B and zoom retain exact millimetres and frame centre', () {
    final f = mountingFixture();
    final point = f.electricalPoints.first;
    point.type = ElectricalPointType.frame;
    point.modules..clear()..addAll([ElectricalModuleType.socket220, ElectricalModuleType.socket220]);
    for (final node in ['a', 'b']) {
      ElectricalMountingService.apply(f, point, dimension(f, node: node));
      final d = ElectricalPlanDimension.resolve(f, point)!;
      expect(d.distanceMm, 600);
      expect((d.base - d.center).distance, 600);
      for (final scale in [.05, .2, .6]) {
        final painter = ElectricalPlanPainter(floor: f, scale: scale,
          origin: Offset.zero, selectedPointId: point.id);
        final layout = painter.dimensionLayouts(const Size(390, 540)).single;
        expect(layout.distanceText, '600 мм');
        expect(layout.baseText, contains('центр рамки'));
        expect((layout.a - layout.b).distance, closeTo(600 * scale, .001));
        expect(layout.distanceRect.overlaps(layout.heightRect), isFalse);
        for (final rect in [layout.distanceRect, layout.heightRect, layout.baseRect]) {
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(390));
        }
      }
    }
  });

  testWidgets('390 dp fan and installation layer render without overflow', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.runAsync(() async {
      final textFont = File('/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf');
      if (await textFont.exists()) {
        await (FontLoader('Roboto')..addFont(Future.value(ByteData.sublistView(await textFont.readAsBytes())))).load();
      }
      final flutterRoot = Platform.environment['FLUTTER_ROOT'];
      if (flutterRoot != null) {
        final icons = File('$flutterRoot/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
        if (await icons.exists()) {
          await (FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(await icons.readAsBytes())))).load();
        }
      }
    });
    final f = mountingFixture();
    ElectricalMountingService.apply(f, f.electricalPoints.first, dimension(f));
    await tester.pumpWidget(MaterialApp(theme: ZamerMasterTheme.dark,
      home: Scaffold(body: RepaintBoundary(key: const ValueKey('kit-preview'),
        child: ElectricalScreen(floor: f, onChanged: () async {})))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('electrical-plan-layers')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('electrical-toggle-mounting-dimensions')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('electrical-fan-select')));
    await tester.pumpAndSettle();
    final canvasFinder = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is ElectricalPlanPainter);
    final paintWidget = tester.widget<CustomPaint>(canvasFinder);
    final painter = paintWidget.painter! as ElectricalPlanPainter;
    final size = tester.getSize(canvasFinder);
    final label = painter.dimensionLayouts(size).single;
    await tester.tapAt(tester.getTopLeft(canvasFinder) + label.heightRect.center);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('electrical-quick-height-input')), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('electrical-quick-height-input')), '450');
    await tester.tap(find.text('Применить'));
    await tester.pumpAndSettle();
    expect(f.electricalPoints.first.heightMm, 450);
    expect(f.electricalPoints.first.mounting!.distanceMm, 600);
    await tester.tap(find.byKey(const ValueKey('electrical-fan-add')));
    await tester.pumpAndSettle();
    for (var i = 0; i < 10 && find.byKey(const ValueKey('electrical-add-appliance')).evaluate().isEmpty; i++) {
      final visibleTools = find.byWidgetPredicate((widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith('electrical-add-'))
          .hitTestable();
      expect(visibleTools, findsWidgets);
      final gesture = await tester.startGesture(tester.getCenter(visibleTools.first));
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const ValueKey('electrical-add-appliance')), findsOneWidget);
    expect(find.byKey(const ValueKey('electrical-fan-add')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.runAsync(() async {
      final context = tester.element(find.byKey(const ValueKey('kit-preview')));
      for (final entry in ZamerElectricIcon.names.values) {
        await precacheImage(AssetImage('assets/electric/icons/${entry.$1}_fan.png'), context);
      }
    });
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(const ValueKey('kit-preview')));
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        final file = File('build/ui-kit-v5/electrical-390.png');
        await file.parent.create(recursive: true);
        await file.writeAsBytes(bytes!.buffer.asUint8List());
      } finally { image.dispose(); }
    });
  });
}

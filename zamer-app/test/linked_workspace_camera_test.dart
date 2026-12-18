import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/planning_objects_screen.dart';
import 'package:zamer_app/services/plan_viewport_link.dart';
import 'package:zamer_app/services/demo_project_factory.dart';

void main() {
  testWidgets('furniture honours plan mode and releases the hidden scene', (tester) async {
    final floor = DemoProjectFactory.create().floors.single;
    const start = PlanViewportSnapshot(
      centerXMm: 2400, centerYMm: -950, pixelsPerMm: .105,
    );
    final link = ValueNotifier<PlanViewportSnapshot?>(start);
    addTearDown(link.dispose);
    bool? request;
    Widget screen(bool live, bool active) => MaterialApp(home: Scaffold(
      body: PlanningObjectsScreen(
        floor: floor, embedded: true, sharedViewport: link,
        viewportActive: active, livePlan: live,
        onLivePlanChanged: (value) => request = value,
        onChanged: () async {},
      ),
    ));
    final gpu = find.byKey(const ValueKey('furniture-top-plan'));
    final cad = find.byKey(const ValueKey('objects-cad'));
    await tester.pumpWidget(screen(false, true));
    expect(cad, findsOneWidget);
    expect(gpu, findsNothing);
    await tester.tap(find.byTooltip('Показать вид сверху'));
    await tester.pump();
    expect(request, isTrue);
    await tester.pumpWidget(screen(true, true));
    expect(gpu, findsOneWidget);
    if (ui.ImageFilter.isShaderFilterSupported) {
      expect(cad, findsNothing);
      expect(find.text('Загружаем план…'), findsOneWidget);
    } else {
      expect(cad, findsOneWidget);
    }
    await tester.pumpWidget(screen(true, false));
    expect(gpu, findsNothing);
    expect(link.value, same(start));
    await tester.pumpWidget(screen(false, true));
    expect(cad, findsOneWidget);
  });

  test('plan and floor retain the full electrical zoom range', () {
    for (final ppm in [.004, .022, .028, .1, .6, .8]) {
      final shot = PlanViewportSnapshot(
        centerXMm: -4260, centerYMm: 9230, pixelsPerMm: ppm,
      );
      for (final size in [const Size(360, 751), const Size(393, 514)]) {
        const origin = Offset(16000, 16000);
        const unit = PlanViewportSnapshot.canvasMmToPx;
        final matrix = shot.toCanvasTransform(
          viewport: size, origin: origin, mmToPx: unit,
        )!;
        final back = PlanViewportSnapshot.capture(
          viewport: size, origin: origin, mmToPx: unit, transform: matrix,
        )!;
        expect(back.nearlyEquals(shot), isTrue);
        const point = Offset(-4010, 9000);
        final actual = MatrixUtils.transformPoint(matrix, origin + point * unit);
        expect((actual - shot.worldToScreen(point, size)).distance, lessThan(.001));
      }
    }
  });

  testWidgets('furniture zoom buttons preserve a panned world centre', (tester) async {
    const start = PlanViewportSnapshot(
      centerXMm: 8400, centerYMm: -7200, pixelsPerMm: .65,
    );
    final link = ValueNotifier<PlanViewportSnapshot?>(start);
    addTearDown(link.dispose);
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: PlanningObjectsScreen(
        embedded: true, sharedViewport: link,
        floor: FloorPlan(id: 'test', name: 'Test'),
        onChanged: () async {},
      ),
    )));
    await tester.pump();
    await tester.tap(find.byIcon(Icons.add_rounded).first);
    await tester.pump();
    expect(link.value!.pixelsPerMm, closeTo(.78, 1e-8));
    expect(link.value!.centerXMm, start.centerXMm);
    expect(link.value!.centerYMm, start.centerYMm);
  });

  testWidgets('a second finger cancels a tentative object move', (tester) async {
    final box = PlanObject(
      id: 'box', type: PlanObjectType.box, xMm: 0, yMm: 0,
      widthMm: 1200, depthMm: 900, heightMm: 800,
    );
    final floor = FloorPlan(id: 'test', name: 'Test', planObjects: [box]);
    var saves = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: PlanningObjectsScreen(
        embedded: true, floor: floor, onChanged: () async { saves++; },
      ),
    )));
    await tester.pump();
    final center = tester.getCenter(find.byKey(const ValueKey('planning-objects-canvas')));
    final first = await tester.startGesture(center, pointer: 1);
    await first.moveBy(const Offset(24, 0));
    await first.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(box.xMm, isNot(0));
    final second = await tester.startGesture(center - const Offset(80, 0), pointer: 2);
    await second.moveBy(const Offset(-45, 0));
    await second.up();
    await first.up();
    await tester.pump();
    expect(box.xMm, 0);
    expect(box.yMm, 0);
    expect(saves, 0);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'electrical_assigned_datums_p10_test.dart' show assignmentFixture, finishStart;

void main() {
  testWidgets('P20.2 choose finished datum from selected point, preserve position and undo', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor = assignmentFixture();
    final initial = floor.toJson();
    var saves = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      ElectricalScreen(floor: floor, labCompactUi: true,
        requestedMode: ElectricalMode.select, onChanged: () async { saves++; }))));
    await tester.pumpAndSettle();
    final plan = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is ElectricalPlanPainter);
    final painter = tester.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter;
    await tester.tapAt(tester.getTopLeft(plan) + painter.p(1350, 200));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('electrical-lab-selection-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('electrical-context-datum')));
    await tester.pumpAndSettle();
    final datum = find.byKey(const ValueKey('electrical-lab-datum-' + finishStart));
    expect(datum, findsOneWidget);
    await tester.ensureVisible(datum);
    await tester.tap(datum);
    await tester.pumpAndSettle();
    expect(floor.electricalPoints.first.xMm, 1350);
    expect(floor.electricalPoints.first.yMm, 200);
    expect(floor.electricalPoints.first.datumAssignment?.fromDatumMm, -572);
    expect(saves, 1);
    await tester.tap(find.byTooltip('Назад'));
    await tester.pumpAndSettle();
    expect(floor.toJson(), initial);
    expect(saves, 2);
    expect(tester.takeException(), isNull);
  });
}

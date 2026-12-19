import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/models/models.dart';
import 'electrical_mounting_test.dart' show mountingFixture;

void main() {
  testWidgets('P19.3 layer toggles are visual only and clear hidden selection', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor = mountingFixture();
    final initial = floor.toJson();
    var saves = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      ElectricalScreen(floor: floor, labCompactUi: true,
        requestedMode: ElectricalMode.select, onChanged: () async { saves++; }))));
    await tester.pumpAndSettle();
    final plan = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is ElectricalPlanPainter);
    ElectricalPlanPainter painter() => tester.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter;
    await tester.tapAt(tester.getTopLeft(plan) + painter().p(700, 200));
    await tester.pumpAndSettle();
    expect(painter().selectedPointId, isNotNull);
    await tester.tap(find.byKey(const ValueKey('electrical-plan-layers')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('electrical-lab-layer-power')));
    await tester.pumpAndSettle();
    expect(painter().visiblePointTypes, isNot(contains(ElectricalPointType.socket)));
    expect(painter().selectedPointId, isNull);
    await tester.tap(find.byKey(const ValueKey('electrical-lab-layer-labels')));
    await tester.pumpAndSettle();
    expect(painter().showPointLabels, isFalse);
    await tester.tap(find.byKey(const ValueKey('electrical-lab-layer-reset')));
    await tester.pumpAndSettle();
    expect(painter().visiblePointTypes, contains(ElectricalPointType.socket));
    expect(painter().showPointLabels, isTrue);
    final done = find.byKey(const ValueKey('electrical-lab-layer-done'));
    await tester.ensureVisible(done);
    await tester.tap(done);
    await tester.pumpAndSettle();
    expect(floor.toJson(), initial);
    expect(saves, 0);
    expect(tester.takeException(), isNull);
  });
}

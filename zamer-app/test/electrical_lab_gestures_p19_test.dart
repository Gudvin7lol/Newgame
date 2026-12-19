import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'electrical_mounting_test.dart' show mountingFixture;

void main() {
  for (final mode in [ElectricalMode.select, ElectricalMode.add]) {
    testWidgets('P19.2 pan and pinch keep project intact: $mode', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final floor = mountingFixture();
      final initial = floor.toJson();
      var saves = 0;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body:
        ElectricalScreen(floor: floor, labCompactUi: true,
          requestedMode: mode, onChanged: () async { saves++; }))));
      await tester.pumpAndSettle();
      final plan = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is ElectricalPlanPainter);
      ElectricalPlanPainter painter() => tester.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter;
      final original = painter().p(700, 200);
      final top = tester.getTopLeft(plan);
      await tester.dragFrom(top + const Offset(50, 80), const Offset(45, 50));
      await tester.pumpAndSettle();
      expect(painter().p(700, 200).dx, greaterThan(original.dx + 15));
      expect(floor.toJson(), initial);
      final beforeScale = painter().scale;
      final first = await tester.startGesture(top + const Offset(65, 110), pointer: 1);
      final second = await tester.startGesture(top + const Offset(155, 110), pointer: 2);
      await second.moveBy(const Offset(65, 0));
      await tester.pump();
      await first.up();
      await second.up();
      await tester.pumpAndSettle();
      expect(painter().scale, greaterThan(beforeScale));
      expect(floor.toJson(), initial);
      expect(saves, 0);
      await tester.tap(find.byKey(const ValueKey('electrical-lab-fit-plan')));
      await tester.pumpAndSettle();
      expect(painter().p(700, 200).dx, closeTo(original.dx, 0.1));
      expect(tester.takeException(), isNull);
    });
  }
}

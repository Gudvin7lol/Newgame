import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'electrical_mounting_test.dart' show mountingFixture;

void main() {
  for (final width in [360.0, 390.0, 430.0]) {
    testWidgets('P19 compact selection and fan at width $width', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final floor = mountingFixture();
      floor.electricalPoints.single.label = 'Фартук кухни';
      floor.electricalPoints.single.circuit = 'Кухня';
      var saves = 0;
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: SafeArea(
        child: ElectricalScreen(floor: floor, labCompactUi: true,
          requestedMode: ElectricalMode.select, onChanged: () async { saves++; }),
      ))));
      await tester.pumpAndSettle();
      final plan = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is ElectricalPlanPainter);
      final painter = tester.widget<CustomPaint>(plan).painter! as ElectricalPlanPainter;
      await tester.tapAt(tester.getTopLeft(plan) + painter.p(700, 200));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('electrical-lab-selection-summary')), findsOneWidget);
      expect(find.byKey(const ValueKey('electrical-compact-inspector')), findsNothing);
      expect(find.byKey(const ValueKey('edit-mounting')), findsNothing);
      expect(find.text('Фартук кухни'), findsWidgets);
      expect(saves, 0);
      final add = find.byKey(const ValueKey('electrical-fan-add'));
      expect(tester.getSize(add).width, greaterThanOrEqualTo(48));
      await tester.tap(add);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('electrical-two-ring-fan')), findsOneWidget);
      expect(find.byKey(const ValueKey('electrical-lab-selection-summary')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('electrical-fan-select')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('electrical-two-ring-fan')), findsNothing);
      expect(floor.electricalPoints, hasLength(1));
      expect(saves, 0);
      expect(tester.takeException(), isNull);
    });
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'package:zamer_app/widgets/cad_plan_painter.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/services/plan_visibility_service.dart';

void main() {
  test('P19.4 enriches existing fixture catalog metadata only', () {
    final floor = electricalLabFixture();
    final bed = floor.planObjects.firstWhere((o) => o.id == 'bed');
    bed.catalogId = '';
    final before = bed.toJson()..['catalogId'] = 'bed-160';
    final electrical = floor.electricalPoints.map((p) => p.toJson()).toList();
    enrichElectricalLabFixture(floor);
    expect(bed.toJson(), before);
    expect(floor.electricalPoints.map((p) => p.toJson()).toList(), electrical);
    expect(floor.planObjects.every((o) => o.catalogId.isNotEmpty), isTrue);
    bed.catalogId = 'custom';
    enrichElectricalLabFixture(floor);
    expect(bed.catalogId, 'custom');
  });

  testWidgets('P19.4 CAD underlay shares electrical transform', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor = electricalLabFixture();
    await tester.pumpWidget(MaterialApp(home: Scaffold(body:
      ElectricalScreen(floor: floor, labCompactUi: true,
        requestedMode: ElectricalMode.select, onChanged: () async {}))));
    await tester.pumpAndSettle();
    final cad = tester.widget<CustomPaint>(find.byKey(
      const ValueKey('electrical-lab-cad-background'))).painter! as CadPlanPainter;
    final electric = tester.widget<CustomPaint>(find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is ElectricalPlanPainter))
      .painter! as ElectricalPlanPainter;
    expect(cad.floor, same(electric.floor));
    expect(cad.mmToPx, electric.scale);
    expect(cad.origin, electric.origin);
    expect(cad.visibleCategories, containsAll([
      PlanDisplayLayer.furniture, PlanDisplayLayer.sanitary, PlanDisplayLayer.openings]));
    expect(cad.visibleCategories, isNot(contains(PlanDisplayLayer.electrical)));
    expect(electric.overlayOnly, isTrue);
    expect(electric.avoidLabelCollisions, isTrue);
    expect(tester.takeException(), isNull);
  });
}

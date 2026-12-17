import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/services/electrical_plan_dimension.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/services/electrical_datum_assignment_service.dart';
import 'electrical_assigned_datums_p10_test.dart' show assignmentFixture, finishStart;

void main() {
  test('P20.1 unassigned axis preview uses nearest endpoint without saving', () {
    final floor = assignmentFixture();
    final point = floor.electricalPoints.first;
    final before = point.toJson();
    final d = ElectricalPlanDimension.axisPreview(floor, point)!;
    expect(d.distanceMm, 1250);
    expect(d.base, const Offset(100, 200));
    expect(d.center, const Offset(1350, 200));
    expect(d.preview, isTrue);
    expect(d.finished, isFalse);
    expect(point.toJson(), before);
    final other = ElectricalPlanDimension.axisPreview(floor, floor.electricalPoints.last)!;
    expect(other.base, const Offset(4100, 200));
    expect(other.distanceMm, 700);
    point.yMm += 50;
    expect(ElectricalPlanDimension.axisPreview(floor, point), isNull);
  });
  test('P20.1 assigned finished dimension takes precedence', () {
    final floor = assignmentFixture();
    final point = floor.electricalPoints.first;
    ElectricalDatumAssignmentService.apply(floor, point.id,
      ElectricalDatumAssignmentService.prepare(floor, point.id, 'w', 1, finishStart));
    final d = ElectricalPlanDimension.resolve(floor, point)!;
    expect(d.distanceMm, 572);
    expect(d.finished, isTrue);
    expect(d.preview, isFalse);
    expect(ElectricalPlanDimension.axisPreview(floor, point), isNull);
    point.xMm += 10;
    expect(ElectricalPlanDimension.resolve(floor, point)!.problem, isNotNull);
    expect(ElectricalPlanDimension.axisPreview(floor, point), isNull);
  });
  testWidgets('P20.1 selected point has axis dimension and anchored labels', (tester) async {
    final floor = assignmentFixture();
    final p = ElectricalPlanPainter(floor: floor, scale: .08,
      origin: const Offset(20, 200), selectedPointId: floor.electricalPoints.first.id,
      detailedMountingDimensions: true);
    final layout = p.dimensionLayouts(const Size(390, 600)).single;
    expect(layout.preview, isTrue);
    expect(layout.distanceText, '1250 мм · ось');
    expect(layout.pointCenter, p.p(1350, 200));
    expect(layout.distanceRect, isNot(Rect.zero));
    expect(layout.baseRect, isNot(Rect.zero));
    expect(layout.heightRect, isNot(Rect.zero));
    await tester.pumpWidget(MaterialApp(home: CustomPaint(painter: p,
      child: const SizedBox.expand())));
    expect(tester.takeException(), isNull);
  });
}

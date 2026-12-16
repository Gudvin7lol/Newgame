import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/geometry_service.dart';

void main() {
  test('P18 fixture models five closed rooms and survives JSON roundtrip', () {
    final floor = electricalLabFixture();
    final restored = FloorPlan.fromJson(floor.toJson());
    expect(restored.id, 'lab-p18');
    expect(restored.nodes.length, 12);
    expect(restored.walls.length, 16);
    expect(restored.planObjects.length, 13);
    expect(restored.electricalPoints.length, 14);
    expect(GeometryService.roomFaces(restored).length, 5);
    expect(restored.toJson(), floor.toJson());
    expect(restored.electricalPoints.map((p) => p.id).toSet().length, 14);
    expect(restored.electricalPoints.where((p) => p.type == ElectricalPointType.panel).length, 1);
    expect(restored.electricalPoints.where((p) => p.type == ElectricalPointType.ceilingLight).length, 5);
    expect(restored.electricalPoints.where((p) => p.modules.length > 1).length, 2);
    for (final wall in restored.walls) {
      expect(restored.wallLengthMm(wall), greaterThan(0));
      expect(restored.nodeById(wall.startNodeId), isNotNull);
      expect(restored.nodeById(wall.endNodeId), isNotNull);
    }
    for (final point in restored.electricalPoints.where((p) => p.isWallDevice)) {
      final wall = restored.wallById(point.wallId!)!;
      final offset = point.wallOffsetMm!;
      final length = restored.wallLengthMm(wall);
      expect(offset, inInclusiveRange(0, length));
      expect(point.wallSide, anyOf(1, -1));
      final a = restored.nodeById(wall.startNodeId)!;
      final b = restored.nodeById(wall.endNodeId)!;
      expect(point.xMm, closeTo(a.xMm + (b.xMm-a.xMm)*offset/length, 0.001));
      expect(point.yMm, closeTo(a.yMm + (b.yMm-a.yMm)*offset/length, 0.001));
      for (final opening in wall.openings) {
        expect(offset < opening.offsetFromStartMm ||
          offset > opening.offsetFromStartMm + opening.widthMm, isTrue);
      }
    }
  });
}

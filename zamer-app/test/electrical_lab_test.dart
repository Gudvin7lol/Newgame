import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';

void main() {
  test('fixture preserves geometry and electrical points across save', () {
    final floor = electricalLabFixture();
    final restored = FloorPlan.fromJson(floor.toJson());
    expect(restored.nodes.length, 6);
    expect(restored.walls.length, 7);
    expect(restored.planObjects.length, 6);
    expect(restored.electricalPoints.length, 4);
    for (final wall in restored.walls) {
      expect(restored.wallLengthMm(wall), greaterThan(0));
    }
    for (final point in restored.electricalPoints.where((p) => p.isWallDevice)) {
      final wall = restored.wallById(point.wallId!)!;
      final offset = point.wallOffsetMm!;
      expect(offset, inInclusiveRange(0, restored.wallLengthMm(wall)));
      for (final opening in wall.openings) {
        expect(offset < opening.offsetFromStartMm ||
          offset > opening.offsetFromStartMm + opening.widthMm, isTrue);
      }
    }
  });
}

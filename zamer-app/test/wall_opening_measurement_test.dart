import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/estimate_service.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/work_surface_service.dart';

MeasureProject bathroom({
  double depth = 2630,
  bool reversed = false,
  double offset = 450,
  double sill = 0,
  double openingHeight = 2100,
}) {
  final floor = FloorPlan(
    id: 'floor',
    name: 'Этаж',
    defaultHeightMm: 2700,
    nodes: [
      PlanNode(id: 'a', xMm: 0, yMm: 0),
      PlanNode(id: 'b', xMm: 1900, yMm: 0),
      PlanNode(id: 'c', xMm: 1900, yMm: depth + 100),
      PlanNode(id: 'd', xMm: 0, yMm: depth + 100),
    ],
    walls: [
      PlanWall(
        id: 'ab',
        startNodeId: reversed ? 'b' : 'a',
        endNodeId: reversed ? 'a' : 'b',
        openings: [
          WallOpening(
            id: 'opening',
            type: sill == 0 ? OpeningType.door : OpeningType.window,
            widthMm: 800,
            heightMm: openingHeight,
            offsetFromStartMm: reversed ? 1900 - offset - 800 : offset,
            sillHeightMm: sill,
          ),
        ],
      ),
      PlanWall(id: 'bc', startNodeId: 'b', endNodeId: 'c'),
      PlanWall(id: 'cd', startNodeId: 'c', endNodeId: 'd'),
      PlanWall(id: 'da', startNodeId: 'd', endNodeId: 'a'),
    ],
  );
  final project = MeasureProject(id: 'p', name: 'Санузел', floors: [floor]);
  GeometryService.syncRoomMetadata(floor);
  final face = GeometryService.roomFaces(floor).single;
  floor.roomMetas.single.materials
    ..wallTileWastePct = 10
    ..wallTileBoxM2 = 1.44;
  WorkSurfaceService.save(project.workBoard, floor, face, {
    for (final wall in floor.walls) wall.id: 2400,
  });
  return project;
}

double quantity(ProjectEstimate estimate, String name) =>
    estimate.lines.singleWhere((line) => line.name == name).quantity;

void main() {
  for (final (depth, expectedArea, boxes) in [
    (2630.0, 19.584, 15),
    (2700.0, 19.92, 16),
  ]) {
    test(
      'measured opening width drives labor and packages at depth $depth',
      () {
        final project = bathroom(depth: depth);
        final work = EstimateService.buildWork(project);
        final materials = EstimateService.build(project);
        final purchase = EstimateService.buildPurchases(project);
        expect(quantity(purchase, 'Плитка на стены'), boxes);
        expect(
          quantity(work, 'Укладка плитки стен'),
          closeTo(expectedArea, 1e-8),
        );
        expect(
          quantity(materials, 'Плитка на стены'),
          closeTo(expectedArea * 1.1, 1e-8),
        );
        final floor = project.floors.single;
        final face = GeometryService.roomFaces(floor).single;
        final surfaces = WorkSurfaceService.walls(
          project.workBoard,
          floor,
          face,
        );
        expect(
          surfaces.fold<double>(0, (s, w) => s + w.netAreaM2),
          closeTo(GeometryService.roomNetWallAreaM2(floor, face), 1e-8),
        );
      },
    );
  }

  for (final reversed in [false, true]) {
    test(
      'opening clipped to inner corner and finish bands, reversed=$reversed',
      () {
        // The clear face starts at 50 mm. The window spans 20..820 mm
        // along the axis and 1900..2600 mm above the floor.
        final project = bathroom(
          reversed: reversed,
          offset: 20,
          sill: 1900,
          openingHeight: 700,
        );
        final floor = project.floors.single;
        final face = GeometryService.roomFaces(floor).single;
        final wall = WorkSurfaceService.walls(
          project.workBoard,
          floor,
          face,
        ).singleWhere((surface) => surface.wallId == 'ab');
        expect(
          GeometryService.roomOpeningsAreaM2(floor, face),
          closeTo(.77 * .7, 1e-8),
        );
        expect(wall.tileAreaM2, closeTo(1.8 * 2.4 - .77 * .5, 1e-8));
        expect(wall.paintAreaM2, closeTo(1.8 * .3 - .77 * .2, 1e-8));
      },
    );
  }
}

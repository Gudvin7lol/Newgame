import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/estimate_service.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/precision_plan.dart';
import 'package:zamer_app/services/putty_takeoff.dart';
import 'package:zamer_app/services/work_surface_service.dart';
import 'package:zamer_app/widgets/putty_sheet.dart';

FloorPlan _room(String id) => PrecisionPlan.preview(
    FloorPlan(id: id, name: id), PlanEdit.room,
    [0, 0, 4000, 3000, 100, 0]);

double _quantity(ProjectEstimate estimate, String name) =>
    estimate.lines.singleWhere((line) => line.name == name).quantity;

void main() {
  test('ordinary measured door and window still give 37.80 - 3.69 = 34.11 m²', () {
    final floor = _room('ordinary');
    floor.walls.first.openings.add(WallOpening(id: 'd', type: OpeningType.door,
        widthMm: 900, heightMm: 2100, offsetFromStartMm: 500));
    floor.walls.last.openings.add(WallOpening(id: 'w', type: OpeningType.window,
        widthMm: 1200, heightMm: 1500, sillHeightMm: 800, offsetFromStartMm: 500));
    GeometryService.syncRoomMetadata(floor);
    final face = GeometryService.roomFaces(floor).single;
    final project = MeasureProject(id: 'p', name: 'Проект', floors: [floor]);

    expect(GeometryService.roomGrossWallAreaM2(floor, face), closeTo(37.8, 1e-8));
    expect(GeometryService.roomOpeningsAreaM2(floor, face), closeTo(3.69, 1e-8));
    expect(GeometryService.roomNetWallAreaM2(floor, face), closeTo(34.11, 1e-8));
    expect(_quantity(EstimateService.buildWork(project), 'Штукатурка стен'),
        closeTo(34.11, 1e-8));
    expect(_quantity(EstimateService.buildWork(project), 'Шпаклёвка стен'),
        closeTo(34.11, 1e-8));
    expect(PuttyRoom.collect([floor]).single.walls, closeTo(34.11, 1e-8));
  });

  test('wall height override clips both gross area and opening, '
      'and floor/project quantities use the same result', () {
    final a = _room('a');
    final b = _room('b');
    GeometryService.syncRoomMetadata(a);
    GeometryService.syncRoomMetadata(b);
    final face = GeometryService.roomFaces(a).single;
    final wall = a.walls.first;
    final edge = face.edges.singleWhere((edge) => edge.wallId == wall.id);
    final width = GeometryService.wallFaceLengthMm(face, edge) / 1000;
    wall.heightOverrideMm = 1800;
    wall.openings.add(WallOpening(id: 'd', type: OpeningType.door,
        widthMm: 900, heightMm: 2100, offsetFromStartMm: 500));
    final expectedGross = 37.8 - width * .9;
    final expectedOpening = .9 * 1.8;
    final expected = expectedGross - expectedOpening;
    final project = MeasureProject(id: 'p', name: 'Проект', floors: [a, b]);
    final settings = a.roomMetas.single.materials;

    expect(GeometryService.roomGrossWallAreaM2(a, face), closeTo(expectedGross, 1e-8));
    expect(GeometryService.roomOpeningsAreaM2(a, face), closeTo(expectedOpening, 1e-8));
    expect(GeometryService.roomNetWallAreaM2(a, face), closeTo(expected, 1e-8));
    expect(PuttyRoom.collect([a]).single.walls, closeTo(expected, 1e-8));
    expect(PuttyTakeoff(PuttyRoom.collect([a, b]),
        kgPerLayer: 1, layers: 1, bagKg: 20).area, closeTo(expected + 37.8, 1e-8));
    final surface = WorkSurfaceService.walls(project.workBoard, a, face)
        .singleWhere((surface) => surface.wallId == wall.id);
    expect(surface.heightM, 1.8);
    expect(surface.netAreaM2, closeTo(width * 1.8 - expectedOpening, 1e-8));
    expect(_quantity(EstimateService.buildWork(project, onlyFloor: a),
        'Штукатурка стен'), closeTo(expected, 1e-8));
    expect(_quantity(EstimateService.buildWork(project, onlyFloor: a),
        'Шпаклёвка стен'), closeTo(expected, 1e-8));
    expect(_quantity(EstimateService.buildWork(project), 'Штукатурка стен'),
        closeTo(expected + 37.8, 1e-8));
    expect(_quantity(EstimateService.build(project, onlyFloor: a), 'Штукатурка'),
        closeTo(expected * settings.plasterThicknessMm * settings.plasterKgM2Mm, 1e-7));
    expect(_quantity(EstimateService.build(project, onlyFloor: a), 'Шпаклёвка'),
        closeTo(expected * settings.puttyCoats * settings.puttyKgM2Coat, 1e-7));
  });

  test('arched opening is deducted once across a tile band through the crown', () {
    final floor = _room('arch');
    GeometryService.syncRoomMetadata(floor);
    final face = GeometryService.roomFaces(floor).single;
    final wall = floor.walls.first;
    final edge = face.edges.singleWhere((edge) => edge.wallId == wall.id);
    final width = GeometryService.wallFaceLengthMm(face, edge) / 1000;
    final opening = WallOpening(
      id: 'arch', type: OpeningType.door, construction: DoorConstruction.arch,
      widthMm: 1000, heightMm: 2100, offsetFromStartMm: 500,
    );
    wall.openings.add(opening);
    final project = MeasureProject(id: 'p', name: 'Арка', floors: [floor]);
    WorkSurfaceService.save(project.workBoard, floor, face, {wall.id: 1800});

    // 1.60 m straight, then a semicircle of radius .50 m.
    final fullOpening = 1.6 + math.pi * .25 / 2;
    // The lower tile band ends .20 m above the arch spring (t = .4).
    const t = .4;
    final lowerOpening = 1.6 + .25 * (math.asin(t) + t * math.sqrt(1 - t * t));
    final expectedTile = width * 1.8 - lowerOpening;
    final expectedNet = 37.8 - fullOpening;
    final expectedPutty = expectedNet - expectedTile;
    final surfaces = WorkSurfaceService.walls(project.workBoard, floor, face);
    final segment = surfaces.singleWhere((surface) => surface.wallId == wall.id);

    expect(GeometryService.openingAreaOnFaceM2(floor, face, edge, opening),
        closeTo(fullOpening, 1e-8));
    expect(segment.tileAreaM2, closeTo(expectedTile, 1e-8));
    expect(segment.paintAreaM2,
        closeTo(width * .9 - (fullOpening - lowerOpening), 1e-8));
    expect(surfaces.fold<double>(0, (n, surface) => n + surface.netAreaM2),
        closeTo(expectedNet, 1e-8));
    expect(GeometryService.roomNetWallAreaM2(floor, face), closeTo(expectedNet, 1e-8));
    expect(_quantity(EstimateService.buildWork(project), 'Штукатурка стен'),
        closeTo(expectedNet, 1e-8));
    expect(_quantity(EstimateService.buildWork(project), 'Шпаклёвка стен'),
        closeTo(expectedPutty, 1e-8));
    expect(PuttyRoom.collect([floor]).single.walls, closeTo(expectedNet, 1e-8));

    // A shortened physical wall cuts through the same crown at t=.4.
    wall.heightOverrideMm = 1800;
    expect(GeometryService.openingAreaOnFaceM2(floor, face, edge, opening),
        closeTo(lowerOpening, 1e-8));
    expect(GeometryService.roomOpeningsAreaM2(floor, face),
        closeTo(lowerOpening, 1e-8));
  });

  test('arch clipped at inside corner keeps original crown rather than '
      'compressing its width', () {
    final floor = FloorPlan(
      id: 'corner', name: 'Угол',
      nodes: [
        PlanNode(id: 'a', xMm: 0, yMm: 0),
        PlanNode(id: 'b', xMm: 4000, yMm: 0),
        PlanNode(id: 'c', xMm: 4000, yMm: 3000),
        PlanNode(id: 'd', xMm: 0, yMm: 3000),
      ],
      walls: [
        PlanWall(id: 'ab', startNodeId: 'a', endNodeId: 'b', thicknessMm: 100),
        PlanWall(id: 'bc', startNodeId: 'b', endNodeId: 'c', thicknessMm: 100),
        PlanWall(id: 'cd', startNodeId: 'c', endNodeId: 'd', thicknessMm: 100),
        PlanWall(id: 'da', startNodeId: 'd', endNodeId: 'a', thicknessMm: 100),
      ],
    );
    GeometryService.syncRoomMetadata(floor);
    final face = GeometryService.roomFaces(floor).single;
    final wall = floor.walls.first;
    final edge = face.edges.singleWhere((edge) => edge.wallId == wall.id);
    final opening = WallOpening(id: 'arch', type: OpeningType.door,
        construction: DoorConstruction.arch, widthMm: 1000, heightMm: 2100,
        offsetFromStartMm: 0);
    wall.openings.add(opening);

    // One 50-mm end is clipped. Integrate the original radius .50 m over the
    // remaining width numerically (independent midpoint quadrature).
    expect(GeometryService.openingWidthOnFaceMm(floor, face, edge, opening),
        closeTo(950, 1e-8));
    const steps = 20000;
    const dx = .95 / steps;
    var crown = 0.0;
    for (var i = 0; i < steps; i++) {
      final x = -.45 + (i + .5) * dx;
      crown += math.sqrt(math.max(0, .25 - x * x)) * dx;
    }
    final expected = .95 * 1.6 + crown;
    expect(GeometryService.openingAreaOnFaceM2(floor, face, edge, opening),
        closeTo(expected, 1e-6));
    expect(GeometryService.openingAreaOnFaceBandM2(floor, face, edge, opening, 0, 1800)
        + GeometryService.openingAreaOnFaceBandM2(floor, face, edge, opening, 1800, 2700),
        closeTo(expected, 1e-6));
  });

  testWidgets('one-tap putty sheet uses shortened physical wall area',
      (tester) async {
    final floor = _room('quick');
    GeometryService.syncRoomMetadata(floor);
    final face = GeometryService.roomFaces(floor).single;
    final wall = floor.walls.first;
    final edge = face.edges.singleWhere((edge) => edge.wallId == wall.id);
    final width = GeometryService.wallFaceLengthMm(face, edge) / 1000;
    wall.heightOverrideMm = 1800;
    wall.openings.add(WallOpening(id: 'd', type: OpeningType.door,
        widthMm: 900, heightMm: 2100, offsetFromStartMm: 500));
    final expected = 37.8 - width * .9 - .9 * 1.8;
    final rooms = PuttyRoom.collect([floor]);
    await tester.pumpWidget(MaterialApp(home: Scaffold(
        body: PuttySheet(rooms, initialRoom: rooms.single))));
    final formatted = expected.toStringAsFixed(2).replaceAll('.', ',');
    expect(find.text('$formatted кг  ·  ${(expected / 20).ceil()} меш.'),
        findsOneWidget);
    expect(find.textContaining('Проёмы −1,62'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

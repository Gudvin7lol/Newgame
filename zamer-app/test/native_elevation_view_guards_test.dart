import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import '../lib/models/models.dart';
import '../lib/renderer3d/native_elevation_view.dart';
import '../lib/services/geometry_service.dart';

void main() {
  final floor = FloorPlan(id: 'f', name: 'Test', nodes: [
    PlanNode(id: 'a', xMm: 0, yMm: 0),
    PlanNode(id: 'b', xMm: 4000, yMm: 0),
  ], walls: [
    PlanWall(id: 'w', startNodeId: 'a', endNodeId: 'b', thicknessMm: 150),
  ]);
  const edge = FaceEdge(wallId: 'w', fromNodeId: 'a', toNodeId: 'b');

  RoomFace room({double depth = 1000, bool clockwise = false}) {
    final y = clockwise ? -depth : depth;
    return RoomFace(
      key: 'r',
      nodeIds: ['a', 'b', 'c', 'd'],
      edges: const [
        edge,
        FaceEdge(wallId: 'w2', fromNodeId: 'b', toNodeId: 'c'),
        FaceEdge(wallId: 'w3', fromNodeId: 'c', toNodeId: 'd'),
        FaceEdge(wallId: 'w4', fromNodeId: 'd', toNodeId: 'a'),
      ],
      innerPolygon: [
        const math.Point<double>(50, 0),
        const math.Point<double>(3950, 0),
        math.Point<double>(3950, y),
        math.Point<double>(50, y),
      ],
      signedAreaMm2: 3900 * y,
    );
  }

  ElevationRun run(FaceEdge e, {bool curved = false}) => ElevationRun(
    id: 'w', edges: [e], lengthMm: 3900, isCurved: curved,
  );

  test('recreated directed edge resolves to the same finished wall face', () {
    final recreated = FaceEdge(wallId: 'w', fromNodeId: 'a', toNodeId: 'b');
    expect(identical(edge, recreated), isFalse);
    final view = NativeElevationView.fromWall(floor, room(), run(recreated), 2700);
    expect(view['center'], [2000.0, 0.0]);
    expect(view['right'], [1.0, 0.0]);
    expect(view['inward'], [0.0, 1.0]);
    expect(view['width'], 3900.0);
    expect(GeometryService.wallFaceLengthMm(room(), recreated), view['width']);
    expect(GeometryService.wallFaceStartShiftMm(floor, room(), recreated), 50.0);
    expect(view['height'], 2700.0);
    expect(view['cutDepth'], 960.0);
    expect(view['backDepth'], 180.0);
  });

  test('inward normal follows room winding and depth stays bounded', () {
    final view = NativeElevationView.fromWall(
      floor, room(depth: 3000, clockwise: true), run(edge), 2700,
    );
    expect(view['inward'], [0.0, -1.0]);
    expect(view['cutDepth'], 1500.0);
  });

  test('reject reversed edge, invalid height, curved run and degenerate room', () {
    const reversed = FaceEdge(wallId: 'w', fromNodeId: 'b', toNodeId: 'a');
    expect(GeometryService.wallFaceEdgeIndex(room(), reversed), -1);
    expect(() => NativeElevationView.fromWall(floor, room(), run(reversed), 2700),
      throwsStateError);
    expect(() => NativeElevationView.fromWall(floor, room(), run(edge), double.nan),
      throwsStateError);
    expect(() => NativeElevationView.fromWall(floor, room(), run(edge, curved: true), 2700),
      throwsArgumentError);
    expect(() => NativeElevationView.fromWall(floor, room(depth: 0), run(edge), 2700),
      throwsStateError);
  });

  test('missing wall cannot silently fall back to a fake thickness', () {
    final missing = FloorPlan(id: 'empty', name: 'Empty');
    expect(() => NativeElevationView.fromWall(missing, room(), run(edge), 2700),
      throwsStateError);
  });
}

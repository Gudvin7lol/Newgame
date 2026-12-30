import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/measure_plan_tool.dart';
import 'package:zamer_app/screens/plan_editor_production_screen.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/plan_viewport_link.dart';
import 'package:zamer_app/services/plan_visibility_service.dart';
import 'package:zamer_app/widgets/cad_dimension_layout.dart';
import 'package:zamer_app/widgets/cad_focus.dart';
import 'package:zamer_app/services/room_interior_dimensions_service.dart';
import 'package:zamer_app/widgets/cad_plan_painter.dart';
import 'package:zamer_app/widgets/cad_plan_painter_v2.dart';

FloorPlan _twoRooms() {
  final floor = FloorPlan(id: 'f', name: 'Этаж', nodes: [
    PlanNode(id: 'a', xMm: 0, yMm: 0),
    PlanNode(id: 'b', xMm: 2000, yMm: 0),
    PlanNode(id: 'c', xMm: 2000, yMm: 2000),
    PlanNode(id: 'd', xMm: 2000, yMm: 4000),
    PlanNode(id: 'e', xMm: 0, yMm: 4000),
    PlanNode(id: 'f', xMm: 0, yMm: 2000),
  ], walls: [
    for (final (id, from, to) in [
      ('ab', 'a', 'b'), ('bc', 'b', 'c'), ('cd', 'c', 'd'),
      ('de', 'd', 'e'), ('ef', 'e', 'f'), ('fa', 'f', 'a'),
    ])
      PlanWall(id: id, startNodeId: from, endNodeId: to, thicknessMm: 200),
    PlanWall(id: 'cross', startNodeId: 'f', endNodeId: 'c',
      thicknessMm: 200, openings: [
        WallOpening(id: 'passage', type: OpeningType.door,
          construction: DoorConstruction.passage, widthMm: 800,
          heightMm: 2100, offsetFromStartMm: 600),
      ]),
  ]);
  GeometryService.syncRoomMetadata(floor);
  for (final meta in floor.roomMetas) {
    // Isolate the opaque CAD substrate from any decorative flooring pattern.
    meta.materials.floorMode = 'none';
  }
  return floor;
}

Future<ByteData> _pixels(FloorPlan floor, {
    CadFocus? focus, bool showWalls = true, bool showOpenings = true,
    bool grid = true, bool showConstruction = true}) async {
  final categories = <PlanDisplayLayer>{
    PlanDisplayLayer.furniture,
    if (showWalls) PlanDisplayLayer.walls,
    if (showOpenings) PlanDisplayLayer.openings,
  };
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder, const Rect.fromLTWH(0, 0, 260, 460));
  CadPlanPainterV2(
    floor: floor, mmToPx: .1, origin: const Offset(30, 30),
    focus: focus, blueprint: true, showGrid: grid, showDimensions: false, showDepth: false,
    visibleCategories: categories,
    visibleLayers: showConstruction ? ProjectLayer.values.toSet() : <ProjectLayer>{},
  ).paint(canvas, const Size(260, 460));
  final picture = recorder.endRecording();
  final image = await picture.toImage(260, 460);
  picture.dispose();
  try {
    return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
  } finally {
    image.dispose();
  }
}

int _pixel(ByteData data, int x, int y) => data.getUint32((y * 260 + x) * 4);

void main() {
  test('CAD dimensions follow selection on both sides of a partition', () {
    final floor = _twoRooms();
    final faces = GeometryService.roomFaces(floor);
    final face = faces.first;
    int count(CadFocus focus, double px) => faces.fold<int>(0, (total, f) =>
      total + RoomInteriorDimensionsService.forFace(f)
          .where((d) => focus.includes(d, f, px)).length);
    expect(count(const CadFocus(), .15), 0);
    expect(count(CadFocus(room: face.key), .05), 2);
    expect(count(CadFocus(room: face.key), .15), 4);
    expect(count(const CadFocus(wall: 'cross'), .05), 2);
    expect(count(const CadFocus(wall: 'cross', opening: 'passage'), .05), 0);
    expect(count(const CadFocus(object: 'chair'), .15), 0);
    expect(count(const CadFocus(all: true), .05), 8);
  });

  test('CAD highlights the selected geometry without changing the saved plan', () async {
    final floor = _twoRooms();
    floor.planObjects.add(PlanObject(id: 'chair', type: PlanObjectType.furniture,
      catalogId: 'chair', xMm: 1000, yMm: 1000, widthMm: 500, depthMm: 500,
      heightMm: 850, rotationDeg: 35));
    final saved = floor.toJson().toString();
    final top = GeometryService.roomFaces(floor).firstWhere((f) => f.centroid.y < 2000);
    final plain = await _pixels(floor);
    for (final (focus, x, y) in [
      (CadFocus(room: top.key), 75, 75),
      (const CadFocus(wall: 'ab'), 130, 30),
      (const CadFocus(wall: 'cross', opening: 'passage'), 130, 230),
      (const CadFocus(object: 'chair'), 130, 130),
    ]) {
      final image = await _pixels(floor, focus: focus);
      expect(_pixel(image, x, y), isNot(_pixel(plain, x, y)));
      expect(_pixel(image, 130, 350), _pixel(plain, 130, 350));
    }
    expect(floor.toJson().toString(), saved);
  });


  testWidgets('production CAD tracks zoom immediately without a tap or '
      'rebuilding the editor during pan', (tester) async {
    tester.view.physicalSize = const Size(480, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor = _twoRooms();
    final before = floor.toJson().toString();
    var saves = 0;
    await tester.pumpWidget(MaterialApp(home: Scaffold(
      body: PlanEditorProductionScreen(
        floor: floor, planTool: MeasurePlanTool.select,
        nativeKitV2: true, livePlan: false,
        onChanged: () async { saves++; },
        onOpenObjects: () {}, onOpenReview: () {}, onOpenPlanGeometry: () {},
      ),
    )));
    await tester.pumpAndSettle();
    final viewer = find.byType(InteractiveViewer);
    final controller = tester.widget<InteractiveViewer>(viewer).transformationController!;
    final canvas = find.byKey(const ValueKey('measure-shared-canvas'));
    CadPlanPainter painter() => tester.widget<CustomPaint>(canvas).painter! as CadPlanPainter;
    expect(painter().blueprint, isTrue);
    expect(painter().focus!.hasDimensions, isFalse);
    expect(painter().visibleCategories, isNot(contains(PlanDisplayLayer.dimensions)));
    expect(painter().zoom, closeTo(PlanViewportSnapshot.canvasScale(controller.value), 1e-8));
    // Select a real point on the top wall, away from inside dimension text.
    final point = MatrixUtils.transformPoint(controller.value,
        painter().origin + const Offset(35, 0));
    await tester.tapAt(tester.getTopLeft(viewer) + point);
    await tester.pumpAndSettle();
    expect(painter().selectedWallId, 'ab');
    expect(painter().focus!.wall, 'ab');
    expect(painter().visibleCategories, contains(PlanDisplayLayer.dimensions));

    // The existing pinch gesture path must update the painter before either
    // finger is released, not only after another selection rebuilds the UI.
    final focal = tester.getRect(viewer).center - const Offset(0, 100);
    final oldScale = painter().zoom;
    final first = await tester.startGesture(focal - const Offset(35, 0), pointer: 21);
    final second = await tester.startGesture(focal + const Offset(35, 0), pointer: 22);
    await tester.pump();
    await first.moveTo(focal - const Offset(70, 0));
    await second.moveTo(focal + const Offset(70, 0));
    await tester.pump();
    expect(painter().zoom, greaterThan(oldScale));
    expect(painter().zoom,
        closeTo(PlanViewportSnapshot.canvasScale(controller.value), 1e-8));
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(painter().selectedWallId, 'ab');

    final editor = tester.element(viewer);
    final viewportCenter = tester.getSize(viewer).center(Offset.zero);
    final sceneCenter = controller.toScene(viewportCenter);
    for (final scale in [.16, 2.4, .45]) {
      controller.value = Matrix4.identity()
        ..translate(viewportCenter.dx - sceneCenter.dx * scale,
            viewportCenter.dy - sceneCenter.dy * scale)
        ..scale(scale);
      await tester.pump();
      final current = painter();
      expect(current.zoom, closeTo(scale, 1e-8));
      final layout = CadDimensionLayout(current.zoom);
      final tiny = layout.place(Offset.zero, const Offset(5, 0), 50)!;
      expect(tiny.height * scale, closeTo(17, 1e-8));
      expect(current.selectedWallId, 'ab');
      expect(tester.element(viewer), same(editor));
    }
    final beforePan = painter();
    controller.value = controller.value.clone()..setTranslationRaw(
        controller.value.storage[12] + 10, controller.value.storage[13], 0);
    await tester.pump();
    expect(painter(), same(beforePan), reason: 'pan does not reconstruct the CAD painter');
    expect(floor.toJson().toString(), before);
    expect(saves, 0);
    expect(tester.takeException(), isNull);
  });

  test('white CAD doorway is opaque with or without walls and obeys '
      'opening/construction filters', () async {
    final floor = _twoRooms();
    expect(GeometryService.roomFaces(floor), hasLength(2));
    final before = floor.toJson().toString();
    final all = await _pixels(floor);
    final onlyOpenings = await _pixels(floor, showWalls: false);
    final noGrid = await _pixels(floor, showWalls: false, grid: false);
    final noOpenings = await _pixels(floor, showOpenings: false);
    final neither = await _pixels(floor, showWalls: false, showOpenings: false);
    final hiddenStage = await _pixels(floor, showConstruction: false);
    // Axis of an 800-mm open passage; sample well clear of the seam/jambs.
    // Includes a grid intersection that would show through an unfilled gap.
    for (final x in [125, 130, 135]) {
      expect(_pixel(all, x, 230), _pixel(onlyOpenings, x, 230));
      expect(_pixel(onlyOpenings, x, 230), _pixel(noGrid, x, 230));
      expect(_pixel(onlyOpenings, x, 230), isNot(_pixel(noOpenings, x, 230)));
    }
    expect(_pixel(onlyOpenings, 130, 230), isNot(_pixel(neither, 130, 230)));
    expect(_pixel(hiddenStage, 130, 230), _pixel(neither, 130, 230));
    expect(floor.toJson().toString(), before);
  });
}


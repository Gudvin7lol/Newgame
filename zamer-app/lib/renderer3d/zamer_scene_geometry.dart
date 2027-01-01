import 'dart:math' as math;

import '../models/models.dart';
import '../services/geometry_service.dart';
import '../services/electrical_light_control_service.dart';
import '../services/electrical_mechanism_edit.dart';
import '../services/layout_service.dart';
import '../services/floor_finish.dart';
import 'rotated_footprint_bounds.dart';

/// Engine-neutral 3D representation of one measured floor.
/// All source dimensions stay in millimetres here. The GPU layer converts once
/// to metres, which keeps measuring math and rendering math from contaminating
/// each other.
class ZamerSceneGeometry {
  ZamerSceneGeometry({
    required this.bounds,
    required this.floors,
    required this.walls,
    required this.objects,
    required this.openings,
    required this.electrical,
    this.switchKeys = const [],
  });

  final ZamerSceneBounds bounds;
  final List<ZamerFloorSurface> floors;
  final List<ZamerWallPiece> walls;
  final List<ZamerObjectPlacement> objects;
  final List<ZamerOpeningPlacement> openings;
  final List<ZamerElectricalPlacement> electrical;
  final List<Map<String, dynamic>> switchKeys;

  factory ZamerSceneGeometry.fromFloor(FloorPlan floor) {
    GeometryService.syncRoomMetadata(floor);
    final faces = GeometryService.roomFaces(floor);
    final floorSurfaces = <ZamerFloorSurface>[];
    for (final face in faces) {
      // The finish polygon ends at the inner faces of walls. That is correct for
      // take-off drawings, but wrong for the 3D finish layer: when a wall is
      // hidden by cutaway it exposes a black strip where the real floor should
      // continue below the wall. Use the room wall centre-line polygon for the
      // render surface. Adjacent rooms meet below the partition centre line, so
      // the visible floor remains one continuous material instead of separate
      // filler planks around each wall.
      final coveragePolygon = face.nodeIds
          .map((id) => floor.nodeById(id))
          .whereType<PlanNode>()
          .map((n) => math.Point<double>(n.xMm, n.yMm))
          .toList(growable: false);
      final polygon = coveragePolygon.length >= 3
          ? coveragePolygon
          : LayoutService.finishPolygon(face);
      if (polygon.length < 3) continue;
      final meta = floor.roomMetaByKey(face.key);
      final settings = meta?.materials ?? RoomMaterialSettings();
      final sharedFloorAnchor =
          meta != null &&
          floor.carpetRoomIds.length > 1 &&
          floor.carpetRoomIds.contains(meta.id);
      final anchor = LayoutService.floorPatternAnchor(floor, face);
      floorSurfaces.add(
        ZamerFloorSurface(
          roomKey: face.key,
          sharedFloorGroup: sharedFloorAnchor,
          polygonMm: polygon,
          materialMode: FloorFinish.mode(settings),
          materialId: settings.floorMaterialId,
          tintArgb: settings.floorTintArgb,
          ceilingMaterialId: settings.ceilingMaterialId,
          ceilingColorArgb: settings.ceilingPaintColorArgb,
          directionDeg: settings.floorDirectionDeg,
          tileWidthMm: settings.tileWidthMm,
          tileHeightMm: settings.tileHeightMm,
          plankLengthMm: settings.laminatePlankLengthMm,
          plankWidthMm: settings.laminatePlankWidthMm,
          laminatePattern: settings.laminatePattern,
          laminateOffsetMode: settings.laminateOffsetMode,
          laminateOffsetXMm: settings.laminateOffsetXMm,
          laminateOffsetYMm: settings.laminateOffsetYMm,
          tilePattern: settings.tilePattern,
          tileOffsetXMm: settings.tileOffsetXMm,
          tileOffsetYMm: settings.tileOffsetYMm,
          groutMm: settings.floorTileGroutMm,
          anchorXMm: anchor.x,
          anchorYMm: anchor.y,
          ceilingHeightMm: meta?.ceilingHeightMm ?? floor.defaultHeightMm,
        ),
      );
    }

    RoomMaterialSettings finishForPoint(double x, double y) {
      RoomFace? best;
      var bestDistance = double.infinity;
      for (final face in faces) {
        final c = face.centroid;
        final dx = c.x - x, dy = c.y - y;
        final d2 = dx * dx + dy * dy;
        if (d2 < bestDistance) {
          bestDistance = d2;
          best = face;
        }
      }
      if (best == null) return RoomMaterialSettings();
      return floor.roomMetaByKey(best.key)?.materials ?? RoomMaterialSettings();
    }

    List<ZamerWallFinishLayer> finishLayersForSegment({
      required Iterable<String> wallIds,
      required double ax,
      required double ay,
      required double bx,
      required double by,
      required String runId,
    }) {
      final ids = wallIds.toSet();
      final midX = (ax + bx) / 2;
      final midY = (ay + by) / 2;
      final dx = bx - ax;
      final dy = by - ay;
      final bySide = <int, ({double distance2, ZamerWallFinishLayer layer})>{};
      for (final face in faces) {
        if (!face.edges.any((edge) => ids.contains(edge.wallId))) continue;
        final c = face.centroid;
        final cross = dx * (c.y - midY) - dy * (c.x - midX);
        if (cross.abs() < 0.001) continue;
        final side = cross > 0 ? 1 : -1;
        final settings =
            floor.roomMetaByKey(face.key)?.materials ?? RoomMaterialSettings();
        final dcx = c.x - midX;
        final dcy = c.y - midY;
        final d2 = dcx * dcx + dcy * dcy;
        final layer = ZamerWallFinishLayer(
          roomKey: face.key,
          sideSign: side,
          materialId: settings.wallMaterialId,
          tileMaterialId: settings.wallTileMaterialId,
          tileEnabled: settings.wallTileEnabledFor(runId),
          tileWidthMm: settings.wallTileWidthMm,
          tileHeightMm: settings.wallTileHeightMm,
          tileOffsetXMm: settings.wallTileXFor(runId),
          tileOffsetYMm: settings.wallTileYFor(runId),
          tileMirrored: settings.wallTileMirroredFor(runId),
          tileRotated: settings.wallTileRotatedFor(runId),
          groutMm: settings.wallTileGroutMm,
          wallColorArgb: settings.wallPaintColorArgb,
          tileTintArgb: settings.wallTileTintArgb,
        );
        final current = bySide[side];
        if (current == null || d2 < current.distance2) {
          bySide[side] = (distance2: d2, layer: layer);
        }
      }
      if (bySide.isEmpty) {
        final settings = finishForPoint(midX, midY);
        return <ZamerWallFinishLayer>[
          ZamerWallFinishLayer(
            roomKey: '',
            sideSign: 1,
            materialId: settings.wallMaterialId,
            tileMaterialId: settings.wallTileMaterialId,
            tileEnabled: settings.wallTileEnabledFor(runId),
            tileWidthMm: settings.wallTileWidthMm,
            tileHeightMm: settings.wallTileHeightMm,
            tileOffsetXMm: settings.wallTileXFor(runId),
            tileOffsetYMm: settings.wallTileYFor(runId),
            tileMirrored: settings.wallTileMirroredFor(runId),
            tileRotated: settings.wallTileRotatedFor(runId),
            groutMm: settings.wallTileGroutMm,
            wallColorArgb: settings.wallPaintColorArgb,
            tileTintArgb: settings.wallTileTintArgb,
          ),
        ];
      }
      return bySide.values.map((entry) => entry.layer).toList(growable: false);
    }

    final wallPieces = <ZamerWallPiece>[];
    final openingPlacements = <ZamerOpeningPlacement>[];
    final handledCurves = <String>{};
    for (final wall in floor.walls) {
      if (wall.projectLayer == ProjectLayer.demolition) continue;
      if (wall.isCurved && wall.curveGroupId != null) {
        final groupId = wall.curveGroupId!;
        if (!handledCurves.add(groupId)) continue;
        final points = GeometryService.smoothCurvePoints(
          floor,
          groupId,
          stepMm: 90,
        );
        if (points.length >= 2) {
          final groupWalls = floor.walls
              .where((w) => w.curveGroupId == groupId)
              .toList();
          final sample = groupWalls.isEmpty ? wall : groupWalls.first;
          final height = sample.heightOverrideMm ?? floor.defaultHeightMm;
          var textureCursorMm = 0.0;
          for (var i = 0; i < points.length - 1; i++) {
            final a = points[i];
            final b = points[i + 1];
            final dx = b.x - a.x;
            final dy = b.y - a.y;
            final len = math.sqrt(dx * dx + dy * dy);
            if (len < 1) continue;
            final finish = finishForPoint((a.x + b.x) / 2, (a.y + b.y) / 2);
            wallPieces.add(
              ZamerWallPiece(
                wallId: sample.id,
                centerXMm: (a.x + b.x) / 2,
                centerYMm: (a.y + b.y) / 2,
                angleRad: math.atan2(dy, dx),
                lengthMm: len + 2,
                thicknessMm: sample.thicknessMm,
                bottomMm: 0,
                heightMm: height,
                textureStartMm: textureCursorMm,
                materialId: finish.wallMaterialId,
                tileMaterialId: finish.wallTileMaterialId,
                tileEnabled: finish.wallTileEnabledFor(groupId),
                tileWidthMm: finish.wallTileWidthMm,
                tileHeightMm: finish.wallTileHeightMm,
                tileOffsetXMm: finish.wallTileXFor(groupId),
                tileOffsetYMm: finish.wallTileYFor(groupId),
                tileMirrored: finish.wallTileMirroredFor(groupId),
                wallColorArgb: finish.wallPaintColorArgb,
                tileTintArgb: finish.wallTileTintArgb,
                finishes: finishLayersForSegment(
                  wallIds: groupWalls.map((w) => w.id),
                  ax: a.x,
                  ay: a.y,
                  bx: b.x,
                  by: b.y,
                  runId: groupId,
                ),
              ),
            );
            textureCursorMm += len;
          }
        }
        continue;
      }

      final a = floor.nodeById(wall.startNodeId);
      final b = floor.nodeById(wall.endNodeId);
      if (a == null || b == null) continue;
      _appendStraightWallPieces(
        floor,
        wall,
        a,
        b,
        wallPieces,
        openingPlacements,
        finishForPoint((a.xMm + b.xMm) / 2, (a.yMm + b.yMm) / 2),
        finishLayersForSegment(
          wallIds: <String>[wall.id],
          ax: a.xMm,
          ay: a.yMm,
          bx: b.xMm,
          by: b.yMm,
          runId: wall.id,
        ),
      );
    }

    final objects = floor.planObjects
        .where((o) => o.layer != ProjectLayer.demolition)
        .map(
          (o) => ZamerObjectPlacement(
            id: o.id,
            catalogId: o.catalogId,finish:o.finish,topFinish:o.topFinish,baseFinish:o.baseFinish,
            type: o.type,
            xMm: o.xMm,
            yMm: o.yMm,
            widthMm: o.widthMm,
            depthMm: o.depthMm,
            heightMm: o.heightMm,
            elevationMm: o.elevationMm,
            rotationRad: o.rotationDeg * math.pi / 180,
          ),
        )
        .toList(growable: false);

    bool isRepresentedByLightingObject(ElectricalPoint point) {
      if (point.id.startsWith('fixture:')) return true;
      if (point.type != ElectricalPointType.wallLight &&
          point.type != ElectricalPointType.ceilingLight) {
        return false;
      }
      for (final object in floor.planObjects) {
        if (object.type != PlanObjectType.lighting ||
            object.layer == ProjectLayer.demolition) {
          continue;
        }
        final dx = object.xMm - point.xMm;
        final dy = object.yMm - point.yMm;
        if (dx * dx + dy * dy <= 260 * 260) return true;
      }
      return false;
    }

    // Resolve ceiling fixtures against the same room height used by elevations.
    double ceilingAt(double x, double y) {
      for (final surface in floorSurfaces) {
        final p = surface.polygonMm;
        var inside = false;
        for (int i = 0, j = p.length - 1; i < p.length; j = i++) {
          final a = p[i], b = p[j];
          if ((a.y > y) != (b.y > y) && x < (b.x - a.x) * (y - a.y) / (b.y - a.y) + a.x) inside = !inside;
        }
        if (inside) return surface.ceilingHeightMm;
      }
      return floor.defaultHeightMm;
    }

    final electrical = floor.electricalPoints
        .where((point) => !isRepresentedByLightingObject(point))
        .map((point) {
          var angle = 0.0;
          var wallThickness = 100.0;
          var x = point.xMm, y = point.yMm;
          if (point.wallId != null) {
            PlanWall? wall;
            for (final candidate in floor.walls) {
              if (candidate.id == point.wallId) {
                wall = candidate;
                break;
              }
            }
            if (wall != null) {
              wallThickness = wall.thicknessMm;
              final a = floor.nodeById(wall.startNodeId);
              final b = floor.nodeById(wall.endNodeId);
              if (a != null && b != null) {
                angle = math.atan2(b.yMm - a.yMm, b.xMm - a.xMm);
                // Match the wall elevation projection: use the same axial
                // station, then let the renderer apply the chosen wall side.
                if (!wall.isCurved) {
                  final ux = math.cos(angle), uy = math.sin(angle);
                  final u = (x - a.xMm) * ux + (y - a.yMm) * uy;
                  x = a.xMm + u * ux; y = a.yMm + u * uy;
                }
              }
            }
          }
          return ZamerElectricalPlacement(
            id: point.id,
            wallId: point.wallId,
            type: point.type,
            xMm: x,
            yMm: y,
            heightMm: point.type == ElectricalPointType.ceilingLight
                ? ceilingAt(x, y) - 35
                : point.heightMm,
            rotationRad: angle,
            wallSide: point.wallSide,
            wallThicknessMm: wallThickness,
            modules: List<ElectricalModuleType>.unmodifiable(point.modules),
            frameVertical: point.frameVertical,
            modulePitchMm: point.modulePitchMm,
            powerW: point.powerW,
          );
        })
        .toList(growable: false);

    // Keep mechanism IDs stable in mixed frames. Never initialize legacy
    // records on the stored floor just to open a view.
    final groups = ElectricalLightControlService.validGroups(floor);
    final keys = <Map<String, dynamic>>[];
    String lampId(String id) {
      final lamp = floor.electricalPoints.firstWhere((p) => p.id == id);
      if (!id.startsWith('fixture:') && isRepresentedByLightingObject(lamp)) {
        var best = 260.0 * 260.0;
        var match = id;
        for (final o in floor.planObjects) {
          if (o.type != PlanObjectType.lighting || o.layer == ProjectLayer.demolition) continue;
          final x = o.xMm - lamp.xMm, y = o.yMm - lamp.yMm;
          if (x*x+y*y <= best) {
            best = x*x+y*y;
            match = 'fixture:${o.id}';
          }
        }
        return match;
      }
      return id;
    }
    for (final point in floor.electricalPoints) {
      if (point.wallId == null || !ElectricalMechanismEdit.supported(point)) continue;
      final opts = ElectricalLightControlService.options(point);
      if (opts.isEmpty) continue;
      final copy = ElectricalPoint.fromJson(point.toJson());
      ElectricalMechanismEdit.initialize(copy);
      for (final key in opts) {
        final slot = copy.mechanismRecords.indexWhere((m) => m.id == key.mechanismId);
        final group = groups.where(key.matches).firstOrNull;
        keys.add({
          'point': point.id, 'slot': slot, 'channel': key.channel,
          'group': group?.id ?? '', 'name': group?.name ?? '',
          'lamps': group?.lightIds.map(lampId).toList() ?? <String>[],
        });
      }
    }
    return ZamerSceneGeometry(
      switchKeys: keys,
      bounds: ZamerSceneBounds.fromFloor(floor),
      floors: floorSurfaces,
      walls: wallPieces,
      objects: objects,
      openings: openingPlacements,
      electrical: electrical,
    );
  }

  static void _appendStraightWallPieces(
    FloorPlan floor,
    PlanWall wall,
    PlanNode a,
    PlanNode b,
    List<ZamerWallPiece> out,
    List<ZamerOpeningPlacement> openingOut,
    RoomMaterialSettings finish,
    List<ZamerWallFinishLayer> finishes,
  ) {
    final dx = b.xMm - a.xMm;
    final dy = b.yMm - a.yMm;
    final length = math.sqrt(dx * dx + dy * dy);
    if (length < 1) return;
    final angle = math.atan2(dy, dx);
    final wallHeight = wall.heightOverrideMm ?? floor.defaultHeightMm;
    final openings = wall.openings.toList()
      ..sort((x, y) => x.offsetFromStartMm.compareTo(y.offsetFromStartMm));

    void addPiece(double from, double to, double bottom, double height) {
      final safeFrom = from.clamp(0.0, length).toDouble();
      final safeTo = to.clamp(0.0, length).toDouble();
      final pieceLength = safeTo - safeFrom;
      if (pieceLength < 2 || height < 2) return;
      final mid = (safeFrom + safeTo) / 2;
      final t = mid / length;
      out.add(
        ZamerWallPiece(
          wallId: wall.id,
          centerXMm: a.xMm + dx * t,
          centerYMm: a.yMm + dy * t,
          angleRad: angle,
          lengthMm: pieceLength,
          thicknessMm: wall.thicknessMm,
          bottomMm: bottom,
          heightMm: height,
          textureStartMm: safeFrom,
          materialId: finish.wallMaterialId,
          tileMaterialId: finish.wallTileMaterialId,
          tileEnabled: finish.wallTileEnabledFor(wall.id),
          tileWidthMm: finish.wallTileWidthMm,
          tileHeightMm: finish.wallTileHeightMm,
          tileOffsetXMm: finish.wallTileXFor(wall.id),
          tileOffsetYMm: finish.wallTileYFor(wall.id),
          tileMirrored: finish.wallTileMirroredFor(wall.id),
          wallColorArgb: finish.wallPaintColorArgb,
          tileTintArgb: finish.wallTileTintArgb,
          finishes: finishes,
        ),
      );
    }

    var cursor = 0.0;
    for (final opening in openings) {
      final start = opening.offsetFromStartMm.clamp(0.0, length).toDouble();
      final end = (opening.offsetFromStartMm + opening.widthMm)
          .clamp(0.0, length)
          .toDouble();
      if (end <= start) continue;
      addPiece(cursor, start, 0, wallHeight);

      final mid = (start + end) / 2;
      final t = mid / length;
      openingOut.add(
        ZamerOpeningPlacement(
          id: opening.id,
          wallId: wall.id,
          exterior: wall.type == WallType.exterior,
          type: opening.type,
          xMm: a.xMm + dx * t,
          yMm: a.yMm + dy * t,
          widthMm: end - start,
          heightMm: opening.heightMm,
          sillHeightMm: opening.type == OpeningType.window
              ? opening.sillHeightMm
              : 0,
          wallThicknessMm: wall.thicknessMm,
          rotationRad: angle,
          openingModelId: opening.openingModelId,
          doorSwing: opening.doorSwing, construction:opening.construction,panes:opening.sashCount,
        ),
      );

      final sill = opening.type == OpeningType.window
          ? opening.sillHeightMm.clamp(0.0, wallHeight).toDouble()
          : 0.0;
      final openingTop = (sill + opening.heightMm)
          .clamp(0.0, wallHeight)
          .toDouble();
      if (sill > 1) addPiece(start, end, 0, sill);
      if(opening.archRise>0){
        const steps=32;
        for(int i=0;i<steps;i++){
          final t=2*(i+.5)/steps-1;
          final drop=opening.archRise*(1-math.sqrt(1-t*t));
          addPiece(start+(end-start)*i/steps,start+(end-start)*(i+1)/steps,openingTop-drop,drop);
        }
      }
      if (openingTop < wallHeight - 1) {
        addPiece(start, end, openingTop, wallHeight - openingTop);
      }
      cursor = math.max(cursor, end);
    }
    addPiece(cursor, length, 0, wallHeight);
  }
}

class ZamerSceneBounds {
  const ZamerSceneBounds(this.minX, this.minY, this.maxX, this.maxY);
  final double minX, minY, maxX, maxY;

  double get widthMm => math.max(1, maxX - minX);
  double get depthMm => math.max(1, maxY - minY);
  double get centerX => (minX + maxX) / 2;
  double get centerY => (minY + maxY) / 2;

  factory ZamerSceneBounds.fromFloor(FloorPlan floor) {
    if (floor.nodes.isEmpty)
      return const ZamerSceneBounds(-1500, -1500, 1500, 1500);
    var minX = floor.nodes.first.xMm;
    var maxX = minX;
    var minY = floor.nodes.first.yMm;
    var maxY = minY;
    for (final n in floor.nodes.skip(1)) {
      minX = math.min(minX, n.xMm);
      maxX = math.max(maxX, n.xMm);
      minY = math.min(minY, n.yMm);
      maxY = math.max(maxY, n.yMm);
    }
    for (final o in floor.planObjects) {
      if (o.layer == ProjectLayer.demolition) continue;
      final footprint = zamerRotatedFootprintHalfExtentsMm(
        widthMm: o.widthMm,
        depthMm: o.depthMm,
        rotationDeg: o.rotationDeg,
      );
      minX = math.min(minX, o.xMm - footprint.halfX);
      maxX = math.max(maxX, o.xMm + footprint.halfX);
      minY = math.min(minY, o.yMm - footprint.halfY);
      maxY = math.max(maxY, o.yMm + footprint.halfY);
    }
    return ZamerSceneBounds(minX, minY, maxX, maxY);
  }
}

class ZamerFloorSurface {
  const ZamerFloorSurface({
    required this.roomKey,
    this.sharedFloorGroup = false,
    required this.polygonMm,
    required this.materialMode,
    required this.materialId,
    required this.tintArgb,
    required this.ceilingMaterialId,
    required this.ceilingColorArgb,
    required this.directionDeg,
    required this.tileWidthMm,
    required this.tileHeightMm,
    required this.plankLengthMm,
    required this.plankWidthMm,
    required this.laminatePattern,
    required this.laminateOffsetMode,
    required this.laminateOffsetXMm,
    required this.laminateOffsetYMm,
    required this.tilePattern,
    required this.tileOffsetXMm,
    required this.tileOffsetYMm,
    required this.groutMm,
    required this.anchorXMm,
    required this.anchorYMm,
    required this.ceilingHeightMm,
  });
  final String roomKey;
  final bool sharedFloorGroup;
  final List<math.Point<double>> polygonMm;
  final String materialMode;
  final String materialId;
  final int tintArgb;
  final String ceilingMaterialId;
  final int ceilingColorArgb;
  final double directionDeg;
  final double tileWidthMm, tileHeightMm, plankLengthMm, plankWidthMm;
  final String laminatePattern, laminateOffsetMode, tilePattern;
  final double laminateOffsetXMm, laminateOffsetYMm;
  final double tileOffsetXMm, tileOffsetYMm, groutMm;
  final double anchorXMm, anchorYMm;
  final double ceilingHeightMm;
}

class ZamerWallFinishLayer {
  const ZamerWallFinishLayer({
    required this.roomKey,
    required this.sideSign,
    required this.materialId,
    required this.tileMaterialId,
    required this.tileEnabled,
    required this.tileWidthMm,
    required this.tileHeightMm,
    required this.tileOffsetXMm,
    required this.tileOffsetYMm,
    required this.tileMirrored,
    required this.tileRotated,
    required this.groutMm,
    required this.wallColorArgb,
    required this.tileTintArgb,
  });

  final String roomKey;
  final int sideSign;
  final String materialId, tileMaterialId;
  final bool tileEnabled, tileMirrored, tileRotated;
  final double tileWidthMm, tileHeightMm, tileOffsetXMm, tileOffsetYMm, groutMm;
  final int wallColorArgb, tileTintArgb;
}

class ZamerWallPiece {
  const ZamerWallPiece({
    required this.wallId,
    required this.centerXMm,
    required this.centerYMm,
    required this.angleRad,
    required this.lengthMm,
    required this.thicknessMm,
    required this.bottomMm,
    required this.heightMm,
    this.textureStartMm = 0,
    required this.materialId,
    required this.tileMaterialId,
    required this.tileEnabled,
    required this.tileWidthMm,
    required this.tileHeightMm,
    required this.tileOffsetXMm,
    required this.tileOffsetYMm,
    required this.tileMirrored,
    required this.wallColorArgb,
    required this.tileTintArgb,
    required this.finishes,
  });
  final String wallId;
  final double centerXMm, centerYMm, angleRad;
  final double lengthMm, thicknessMm, bottomMm, heightMm;
  final double textureStartMm;
  final String materialId, tileMaterialId;
  final bool tileEnabled;
  final double tileWidthMm, tileHeightMm, tileOffsetXMm, tileOffsetYMm;
  final bool tileMirrored;
  final int wallColorArgb, tileTintArgb;
  final List<ZamerWallFinishLayer> finishes;
}

class ZamerOpeningPlacement {
  const ZamerOpeningPlacement({
    required this.id,
    required this.wallId,
    required this.type,
    required this.xMm,
    required this.yMm,
    required this.widthMm,
    required this.heightMm,
    required this.sillHeightMm,
    required this.wallThicknessMm,
    required this.rotationRad,
    this.openingModelId = '',
    this.exterior = false,
    required this.doorSwing,this.construction=DoorConstruction.single,this.panes=2,
  });

  final String id, wallId;
  final OpeningType type;
  final double xMm, yMm, widthMm, heightMm, sillHeightMm;
  final double wallThicknessMm, rotationRad;
  final String openingModelId;
  final bool exterior;
  final DoorSwing doorSwing;
  final DoorConstruction construction;
  final int panes;
}

class ZamerElectricalPlacement {
  const ZamerElectricalPlacement({
    required this.id,
    required this.wallId,
    required this.type,
    required this.xMm,
    required this.yMm,
    required this.heightMm,
    required this.rotationRad,
    required this.wallSide,
    required this.wallThicknessMm,
    required this.modules,
    required this.frameVertical,
    this.modulePitchMm = 71,
    this.powerW = 0,
  });

  final String id;
  final String? wallId;
  final ElectricalPointType type;
  final double xMm, yMm, heightMm, rotationRad, wallThicknessMm;
  final int wallSide;
  final List<ElectricalModuleType> modules;
  final bool frameVertical;
  final double modulePitchMm, powerW;
}

class ZamerObjectPlacement {
  const ZamerObjectPlacement({
    required this.id,
    required this.catalogId,this.finish='',this.topFinish='',this.baseFinish='',
    required this.type,
    required this.xMm,
    required this.yMm,
    required this.widthMm,
    required this.depthMm,
    required this.heightMm,
    required this.elevationMm,
    required this.rotationRad,
  });
  final String id, catalogId,finish,topFinish,baseFinish;
  final PlanObjectType type;
  final double xMm, yMm, widthMm, depthMm, heightMm, elevationMm, rotationRad;
}

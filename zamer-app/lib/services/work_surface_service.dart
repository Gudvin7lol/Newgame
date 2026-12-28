import 'dart:math' as math;

import '../models/models.dart';
import '../models/work_board.dart';
import 'geometry_service.dart';

/// A single room-facing wall surface. The opposite room has its own finish.
class WorkWallSurface {
  const WorkWallSurface({
    required this.wallId, required this.label, required this.widthM,
    required this.heightM, required this.netAreaM2,
    required this.tileAreaM2, required this.paintAreaM2,
    required this.tileHeightMm,
  });
  final String wallId, label;
  final double widthM, heightM, netAreaM2, tileAreaM2, paintAreaM2,
      tileHeightMm;
}

/// Retained tile is a net measured area, not a located wall zone. A
/// legacy aggregate can be deducted only if it cannot overlap planned new
/// tile. Mixed quantities require review instead of guessing the overlap.
class RoomWallTakeoff {
  const RoomWallTakeoff(this.netWalls, this.newTile, this.retainedTile);
  final double netWalls, newTile, retainedTile;

  String? get reviewReason {
    if (!retainedTile.isFinite || retainedTile < 0 ||
        retainedTile > netWalls + 1e-8) {
      return 'Проверьте площадь оставляемой плитки после вычета проёмов';
    }
    if (retainedTile > 0 && newTile > 0.0001) {
      return 'Оставляемая и новая плитка: требуется раздельная разметка, '
          'пересечение площадей неизвестно';
    }
    return null;
  }

  double? get plasterArea => reviewReason == null
      ? math.max(0.0, netWalls - retainedTile) : null;
  double? get puttyArea => reviewReason == null
      ? math.max(0.0, netWalls - newTile - retainedTile) : null;
}

/// Wall-finish takeoff with openings clipped to paint/tile height bands.
class WorkSurfaceService {
  // The estimate and the field summary must use the same manual quantities.
  static Map<String,double> manualAreas(WorkBoard board, FloorPlan floor, RoomMeta meta) {
    final result=<String,double>{};
    for(final task in board.tasks){
      final code=task.operationCode;
      if(task.fullyAccepted || (task.generatedKey!=null && !task.quantityOverride))continue;
      if(task.floorId!=floor.id || task.roomId!=meta.id || code==null ||
          task.needsQuantityReview || task.unit!='м²' || task.quantity<=0 || !task.quantity.isFinite)continue;
      result[code]=(result[code]??0)+task.quantity;
    }
    return result;
  }

  static const finishCodes = <String>{
    'wall_paint', 'wall_wallpaper', 'wall_tile', 'tile_wall_porcelain',
    'tile_mosaic', 'tile_large_format', 'wall_paint_extra_coat',
    'wall_putty', 'wall_plaster', 'wall_primer', 'wall_prime_finish',
  };

  static bool hasAssignments(WorkBoard board, FloorPlan floor, RoomMeta room) =>
      board.wallFinishes.any((f) =>
          f.floorId == floor.id && f.roomId == room.id);

  static double tileHeightFor(
    WorkBoard board, FloorPlan floor, RoomFace face, String wallId,
    {Map<String, double>? previewHeights}
  ) {
    final room = floor.roomMetaByKey(face.key);
    final height = GeometryService.roomHeightMm(floor, face);
    if (room == null) return 0;
    if (previewHeights?.containsKey(wallId) == true) {
      return previewHeights![wallId]!.clamp(0.0, height).toDouble();
    }
    final found = board.wallFinishes.where((f) =>
        f.floorId == floor.id && f.roomId == room.id && f.wallId == wallId);
    if (found.isNotEmpty) {
      return found.last.tileHeightMm.clamp(0.0, height).toDouble();
    }
    if (!hasAssignments(board, floor, room) && room.materials.wallTile) {
      return height;
    }
    return 0;
  }

  static List<WorkWallSurface> walls(
      WorkBoard board, FloorPlan floor, RoomFace face,
      {Map<String, double>? previewHeights}) {
    final result = <WorkWallSurface>[];
    if (face.innerPolygon.length != face.edges.length) return result;
    final height = math.max(0, GeometryService.roomHeightMm(floor, face));
    if (height <= 0) return result;
    for (var i = 0; i < face.edges.length; i++) {
      final wall = floor.wallById(face.edges[i].wallId);
      if (wall == null) continue;
      final a = face.innerPolygon[i];
      final b = face.innerPolygon[(i + 1) % face.innerPolygon.length];
      final dx = b.x - a.x, dy = b.y - a.y;
      final innerLength = math.sqrt(dx * dx + dy * dy);
      final centerLength = floor.wallLengthMm(wall);
      if (innerLength < 1 || centerLength < 1) continue;
      final wallHeight = GeometryService.roomFaceWallHeightMm(
          floor, face, face.edges[i]);
      final tileHeight = tileHeightFor(board, floor, face, wall.id,
          previewHeights: previewHeights).clamp(0.0, wallHeight).toDouble();
      var tileArea = innerLength * tileHeight / 1000000;
      var paintArea = innerLength * (wallHeight - tileHeight) / 1000000;
      for (final opening in wall.openings) {
        // Clip the same opening geometry against both finish bands.
        // Quick takeoff, paint/tile and plaster therefore share deductions.
        tileArea -= GeometryService.openingAreaOnFaceBandM2(
            floor, face, face.edges[i], opening, 0, tileHeight);
        paintArea -= GeometryService.openingAreaOnFaceBandM2(
            floor, face, face.edges[i], opening, tileHeight, wallHeight);
      }
      tileArea = math.max(0.0, tileArea);
      paintArea = math.max(0.0, paintArea);
      result.add(WorkWallSurface(
        wallId: wall.id, label: 'Стена ' + (i + 1).toString(),
        widthM: innerLength / 1000, heightM: wallHeight / 1000,
        netAreaM2: tileArea + paintArea, tileAreaM2: tileArea,
        paintAreaM2: paintArea, tileHeightMm: tileHeight,
      ));
    }
    return result;
  }

  static RoomWallTakeoff roomTakeoff(
      WorkBoard board, FloorPlan floor, RoomFace face) {
    final surfaces = walls(board, floor, face);
    final net = surfaces.fold<double>(0, (n, wall) => n + wall.netAreaM2);
    final tile = surfaces.fold<double>(0, (n, wall) => n + wall.tileAreaM2);
    return RoomWallTakeoff(net, tile,
        floor.roomMetaByKey(face.key)?.retainedTileM2 ?? 0);
  }

  static bool isTile(String code) =>
      code == 'wall_tile' || code.startsWith('tile_wall_') ||
      code == 'tile_mosaic' || code == 'tile_large_format';

  static bool _isBaseFinish(String code) =>
      code == 'wall_plaster' || code == 'wall_primer';

  static double areaForCode(
      WorkBoard board, FloorPlan floor, RoomFace face, String code) {
    final takeoff = roomTakeoff(board, floor, face);
    if (takeoff.reviewReason != null) return double.nan;
    if (isTile(code)) return takeoff.newTile;
    return (_isBaseFinish(code) ? takeoff.plasterArea : takeoff.puttyArea)!;
  }

  static List<String> wallIdsForCode(
      WorkBoard board, FloorPlan floor, RoomFace face, String code) => [
    for (final wall in walls(board, floor, face))
      if ((isTile(code) ? wall.tileAreaM2 : _isBaseFinish(code) ? wall.netAreaM2 : wall.paintAreaM2) > .0001)
        wall.wallId,
  ];

  static void save(
      WorkBoard board, FloorPlan floor, RoomFace face,
      Map<String, double> tileHeights) {
    final room = floor.roomMetaByKey(face.key);
    if (room == null) throw StateError('Помещение не найдено.');
    final known = face.edges.map((e) => e.wallId).toSet();
    final maxHeight = GeometryService.roomHeightMm(floor, face);
    final updated = <WorkWallFinish>[];
    for (final entry in tileHeights.entries) {
      if (!known.contains(entry.key) ||
          !entry.value.isFinite || entry.value < 0 ||
          entry.value > maxHeight) {
        throw ArgumentError.value(entry.value, entry.key,
          'Высота облицовки вне допустимого диапазона.');
      }
      updated.add(WorkWallFinish(
        floorId: floor.id, roomId: room.id,
        wallId: entry.key, tileHeightMm: entry.value,
      ));
    }
    board.wallFinishes.removeWhere((f) =>
        f.floorId == floor.id && f.roomId == room.id);
    board.wallFinishes.addAll(updated);
  }

  /// Refresh only untouched auto-generated tasks. Work that already started
  /// is never silently modified. If the new assigned area is zero, the task
  /// remains in the dependency graph but is blocked for quantity review.
  static int refreshUnstartedFinishes(
      WorkBoard board, FloorPlan floor, RoomFace face) {
    final room = floor.roomMetaByKey(face.key);
    if (room == null) return 0;
    var updated = 0;
    for (final task in board.tasks) {
      if (task.floorId != floor.id || task.roomId != room.id ||
          task.generatedKey == null ||
          task.operationCode == null ||
          !finishCodes.contains(task.operationCode)) continue;
      final area = areaForCode(
          board, floor, face, task.operationCode!);
      if (!area.isFinite) {
        task.needsQuantityReview = true;
        updated++;
        continue;
      }
      if (task.done > 0 || task.accepted > 0 || task.quantityOverride) {
        // Preserve accepted history; changed geometry needs explicit review.
        if ((area - task.quantity).abs() > .02) {
          task.needsQuantityReview = true;
          updated++;
        }
        continue;
      }
      if (area <= .0001 || task.quantity <= 0) {
        // Never silently erase a scheduled task that other tasks depend on.
        // Flag it for review and prohibit recording new done quantities until
        // the user either revises its scope or cancels it explicitly.
        task.needsQuantityReview = true;
        task.surfaceWallIds.clear();
        updated++;
        continue;
      }
      final previous = task.quantity;
      task.quantity = double.parse(area.toStringAsFixed(2));
      task.hours *= task.quantity / previous;
      task.needsQuantityReview = false;
      task.surfaceWallIds
        ..clear()
        ..addAll(wallIdsForCode(
          board, floor, face, task.operationCode!));
      updated++;
    }
    return updated;
  }
}

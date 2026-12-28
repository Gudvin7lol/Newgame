import '../models/models.dart';
import '../models/work_board.dart';
import 'work_surface_service.dart';
import 'geometry_service.dart';

class PuttyRoom {
  const PuttyRoom(this.floorId, this.faceKey, this.name, this.walls, this.openings,
      this.ceiling, [this.tile = 0, this.newTile = 0, this.skirting = 0, this.windowReveals = 0, this.doorReveals = 0, this.reviewOpenings = 0, this.settings, this.manualPuttyM2]);
  final String floorId, faceKey, name;
  final double skirting, windowReveals, doorReveals;
  final int reviewOpenings;
  final RoomMaterialSettings? settings;
  final double? manualPuttyM2;
  final double walls, openings, ceiling, tile, newTile;

  String? reviewReasonFor(double retained) =>
      RoomWallTakeoff(walls, newTile, retained).reviewReason;

  static List<PuttyRoom> collect(List<FloorPlan> floors, {WorkBoard? board}) {
    final rooms = <PuttyRoom>[];
    final work = board ?? WorkBoard();
    for (final floor in floors) {
      final faces = GeometryService.roomFaces(floor);
      for (final (index, face) in faces.indexed) {
        final meta = floor.roomMetaByKey(face.key);
        final title = meta?.name ?? 'Помещение ${index + 1}';
        final takeoff = WorkSurfaceService.roomTakeoff(work, floor, face);
        var windows = 0.0, doors = 0.0;
        var review = 0;
        for (final edge in face.edges) {
          final wall = floor.wallById(edge.wallId);
          if (wall == null) continue;
          for (final opening in wall.openings) {
            final width = GeometryService.openingWidthOnFaceMm(floor, face, edge, opening);
            if (width <= 0) continue;
            final height = GeometryService.roomFaceWallHeightMm(floor, face, edge);
            if (opening.archRise > 0 || (width - opening.widthMm).abs() > 0.01 ||
                opening.sillHeightMm < 0 || opening.heightMm <= 0 ||
                opening.sillHeightMm + opening.heightMm > height + .01) {
              review++;
              continue;
            }
            final m = (width + 2 * opening.heightMm) / 1000;
            if (opening.type == OpeningType.window) {
              windows += m;
            } else {
              doors += m;
            }
          }
        }
        rooms.add(PuttyRoom(
          floor.id, face.key, floors.length > 1 ? '${floor.name} · $title' : title,
          takeoff.netWalls, GeometryService.roomOpeningsAreaM2(floor, face),
          face.areaM2, takeoff.retainedTile, takeoff.newTile,
          GeometryService.roomSkirtingM(floor, face), windows, doors, review,
          meta?.materials ?? RoomMaterialSettings(),
          meta == null ? null : WorkSurfaceService.manualAreas(work, floor, meta)['wall_putty'],
        ));
      }
    }
    return rooms;
  }
}

class PuttyTakeoff {
  const PuttyTakeoff._(this.area, this.kg, this.bags, this.deducted, this.tile);
  final double area, kg, deducted, tile;
  final int bags;

  factory PuttyTakeoff(Iterable<PuttyRoom> rooms, {
    required double kgPerLayer, required int layers, required double bagKg,
    double thicknessMm = 1, double reservePercent = 0, bool walls = true, bool ceiling = false,
  }) {
    if (!thicknessMm.isFinite || thicknessMm <= 0 || !kgPerLayer.isFinite || kgPerLayer <= 0 || !bagKg.isFinite ||
        bagKg <= 0 || layers < 1 || !reservePercent.isFinite ||
        reservePercent < 0 || !(walls || ceiling)) {
      throw ArgumentError('Проверьте параметры расчёта');
    }
    var area = 0.0, deducted = 0.0, tile = 0.0;
    for (final room in rooms) {
      if (walls) {
        final issue = room.reviewReasonFor(room.tile);
        if (issue != null) throw ArgumentError(issue);
        area += (room.walls - room.newTile - room.tile)
            .clamp(0, double.infinity).toDouble();
        tile += room.tile + room.newTile;
        deducted += room.openings;
      }
      if (ceiling) area += room.ceiling;
    }
    final kg = area * kgPerLayer * thicknessMm * layers * (1 + reservePercent / 100);
    final packs = kg / bagKg;
    if (!packs.isFinite || packs < 0) throw ArgumentError('Проверьте площадь и расход');
    // Round only the combined order. Ignore floating point noise at a full bag.
    final count = packs > 0 && packs < 1 ? 1 : (packs - 1e-10).ceil();
    return PuttyTakeoff._(area, kg, count, deducted, tile);
  }
}


/// Saved wall specifications only. A preview of one uniform rate is separate.
class ApartmentPuttyOrder {
  ApartmentPuttyOrder(Iterable<PuttyRoom> rooms) {
    for (final room in rooms) {
      final s = room.settings;
      if (s == null || !s.wallPutty) continue;
      final reason = room.reviewReasonFor(room.tile);
      if (reason != null || !s.validPutty) {
        issues.add('${room.name} · ${reason ?? "Проверьте параметры шпаклёвки"}');
        continue;
      }
      final net = room.walls - room.newTile - room.tile;
      if (net <= .0001) continue;
      final area = room.manualPuttyM2 ?? net;
      final mix = PuttyTakeoff([PuttyRoom(room.floorId, room.faceKey, room.name, area, 0, 0)],
        kgPerLayer: s.puttyKgM2Coat, layers: s.puttyCoats, bagKg: s.puttyBagKg,
        thicknessMm: s.puttyThicknessMm, reservePercent: s.puttyReservePct);
      totalM2 += area;
      totalKg += mix.kg;
      rows.add((room, mix));
      final key = s.puttyBagKg.toStringAsFixed(6);
      _kg[key] = (_kg[key] ?? 0) + mix.kg;
      _weights.putIfAbsent(key, () => s.puttyBagKg);
    }
  }

  double totalM2 = 0, totalKg = 0;
  final issues = <String>[];
  final rows = <(PuttyRoom, PuttyTakeoff)>[];
  final _kg = <String, double>{};
  final _weights = <String, double>{};

  Map<double,int> get bags => {
    for (final e in _kg.entries)
      _weights[e.key]!: (e.value / _weights[e.key]! - 1e-9).ceil(),
  };
}


/// Copy only the specification selected in the wall preparation sheet.
/// Floor, tile, colours, project prices and accepted work are independent.
class WallPrepBatch {
  static RoomMaterialSettings copyOnto(
      RoomMaterialSettings original, RoomMaterialSettings recipe) {
    final s = RoomMaterialSettings.fromJson(original.toJson())
      ..wallPutty = true
      ..underWallpaper = recipe.underWallpaper
      ..wallPaint = !recipe.underWallpaper
      ..puttyCoats = recipe.puttyCoats
      ..puttyKgM2Coat = recipe.puttyKgM2Coat
      ..puttyThicknessMm = recipe.puttyThicknessMm
      ..puttyReservePct = recipe.puttyReservePct
      ..puttyBagKg = recipe.puttyBagKg
      ..glassFleece = recipe.glassFleece;
    if (recipe.glassFleece) {
      s..fleeceRollM2 = recipe.fleeceRollM2
       ..fleeceWastePct = recipe.fleeceWastePct
       ..fleeceGlueKgM2 = recipe.fleeceGlueKgM2
       ..fleeceGluePackKg = recipe.fleeceGluePackKg;
    }
    return s;
  }

  static Future<void> apply(FloorPlan floor, WorkBoard board, Set<String> keys,
      RoomMaterialSettings recipe, Future<void> Function() save) async {
    if (keys.isEmpty || !recipe.validPutty || (recipe.glassFleece && !recipe.validFleece)) {
      throw ArgumentError('Проверьте параметры отделки');
    }
    final locked = lockedFaces(floor, board);
    final original = <RoomMeta,RoomMaterialSettings>{};
    for (final face in GeometryService.roomFaces(floor)) {
      if (!keys.contains(face.key)) continue;
      final room = floor.roomMetaByKey(face.key);
      final net = WorkSurfaceService.roomTakeoff(board, floor, face).puttyArea;
      if (room == null || net == null || net <= .0001 ||
          locked.contains(face.key)) {
        throw StateError('Проверьте площади и начатые работы');
      }
      original[room] = room.materials;
    }
    if (original.length != keys.length) throw StateError('Состав комнат изменился');
    try {
      for (final entry in original.entries) {
        entry.key.materials = copyOnto(entry.value, recipe);
      }
      await save();
    } catch (_) {
      for (final entry in original.entries) {
        entry.key.materials = entry.value;
      }
      rethrow;
    }
  }

  static Set<String> lockedFaces(FloorPlan floor, WorkBoard board) => {
    for (final room in floor.roomMetas)
      if (board.tasks.any((t) => t.roomId == room.id && t.floorId == floor.id &&
          const {'wall_paint','wall_putty','wall_wallpaper','wall_prime_finish'}.contains(t.operationCode)
          && (t.done > 0 || t.accepted > 0 || t.needsQuantityReview))) room.faceKey,
  };
}

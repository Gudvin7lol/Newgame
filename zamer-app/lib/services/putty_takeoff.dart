import '../models/models.dart';
import '../models/work_board.dart';
import 'work_surface_service.dart';
import 'geometry_service.dart';

class PuttyRoom {
  const PuttyRoom(this.floorId, this.faceKey, this.name, this.walls, this.openings,
      this.ceiling, [this.tile = 0, this.newTile = 0]);
  final String floorId, faceKey, name;
  final double walls, openings, ceiling, tile, newTile;

  String? reviewReasonFor(double retained) =>
      RoomWallTakeoff(walls, newTile, retained).reviewReason;

  static List<PuttyRoom> collect(List<FloorPlan> floors, {WorkBoard? board}) {
    final rooms = <PuttyRoom>[];
    final work = board ?? WorkBoard();
    for (final floor in floors) {
      final faces = GeometryService.roomFaces(floor);
      for (final (index, face) in faces.indexed) {
        final title = floor.roomMetaByKey(face.key)?.name ?? 'Помещение ${index + 1}';
        final takeoff = WorkSurfaceService.roomTakeoff(work, floor, face);
        rooms.add(PuttyRoom(
          floor.id, face.key, floors.length > 1 ? '${floor.name} · $title' : title,
          takeoff.netWalls, GeometryService.roomOpeningsAreaM2(floor, face),
          face.areaM2, takeoff.retainedTile, takeoff.newTile,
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

import '../models/models.dart';
import 'geometry_service.dart';

class PuttyRoom {
  const PuttyRoom(this.floorId, this.faceKey, this.name, this.walls, this.openings, this.ceiling);
  final String floorId, faceKey, name;
  final double walls, openings, ceiling;

  static List<PuttyRoom> collect(List<FloorPlan> floors) {
    final rooms = <PuttyRoom>[];
    for (final floor in floors) {
      final faces = GeometryService.roomFaces(floor);
      for (final (index, face) in faces.indexed) {
        final title = floor.roomMetaByKey(face.key)?.name ?? 'Помещение ${index + 1}';
        rooms.add(PuttyRoom(
          floor.id, face.key, floors.length > 1 ? '${floor.name} · $title' : title,
          GeometryService.roomNetWallAreaM2(floor, face),
          GeometryService.roomOpeningsAreaM2(floor, face),
          face.areaM2,
        ));
      }
    }
    return rooms;
  }
}

class PuttyTakeoff {
  const PuttyTakeoff._(this.area, this.kg, this.bags, this.deducted);
  final double area, kg, deducted;
  final int bags;

  factory PuttyTakeoff(Iterable<PuttyRoom> rooms, {
    required double kgPerLayer, required int layers, required double bagKg,
    double reservePercent = 0, bool walls = true, bool ceiling = false,
  }) {
    if (!kgPerLayer.isFinite || kgPerLayer <= 0 || !bagKg.isFinite ||
        bagKg <= 0 || layers < 1 || !reservePercent.isFinite ||
        reservePercent < 0 || !(walls || ceiling)) {
      throw ArgumentError('Проверьте параметры расчёта');
    }
    var area = 0.0, deducted = 0.0;
    for (final room in rooms) {
      if (walls) {
        area += room.walls;
        deducted += room.openings;
      }
      if (ceiling) area += room.ceiling;
    }
    final kg = area * kgPerLayer * layers * (1 + reservePercent / 100);
    final packs = kg / bagKg;
    if (!packs.isFinite || packs < 0) throw ArgumentError('Проверьте площадь и расход');
    // Round only the combined order. Ignore floating point noise at a full bag.
    final count = packs > 0 && packs < 1 ? 1 : (packs - 1e-10).ceil();
    return PuttyTakeoff._(area, kg, count, deducted);
  }
}

import 'dart:ui' show Offset;

import '../models/models.dart';
import 'electrical_light_control_service.dart';
import 'electrical_room_geometry.dart';
import 'geometry_service.dart';

/// Derived once per edit. Point IDs link to the draft, never to a circuit.
class ElectricalLightRoom {
  const ElectricalLightRoom(this.face, this.name, this.available, this.busyCount);

  final RoomFace face;
  final String name;
  final Set<String> available;
  final int busyCount;

  Set<String> toggle(Set<String> selected) {
    final result = Set<String>.of(selected);
    if (selected.containsAll(available)) {
      result.removeAll(available);
    } else {
      result.addAll(available);
    }
    return result;
  }
}

class ElectricalLightRooms {
  const ElectricalLightRooms._(this.rooms, this.unplaced);

  final List<ElectricalLightRoom> rooms;
  final Set<String> unplaced;

  factory ElectricalLightRooms.inspect(FloorPlan floor, String draftId, {Set<String>? reserved}) {
    final faces = GeometryService.roomFaces(floor);
    final occupied = reserved ?? <String>{
      for (final g in floor.lightGroups)
        if (g.id != draftId) ...g.lightIds,
    };
    final counts = <String, int>{};
    for (final p in floor.electricalPoints) {
      counts[p.id] = (counts[p.id] ?? 0) + 1;
    }
    final free = {for (final face in faces) face: <String>{}};
    final busy = <RoomFace, int>{};
    final unplaced = <String>{};
    for (final p in floor.electricalPoints) {
      if (!ElectricalLightControlService.isLight(p)) continue;
      final wallLamp = p.type == ElectricalPointType.wallLight;
      final valid = counts[p.id] == 1 && p.id.isNotEmpty &&
          p.xMm.isFinite && p.yMm.isFinite &&
          (p.wallOffsetMm?.isFinite ?? true) &&
          (wallLamp ? p.wallId != null : p.wallId == null);
      final face = valid ? ElectricalRoomGeometry.roomFor(floor, p, faces) : null;
      if (face == null) {
        unplaced.add(p.id);
      } else if (occupied.contains(p.id)) {
        busy[face] = (busy[face] ?? 0) + 1;
      } else {
        free[face]!.add(p.id);
      }
    }
    final rooms = <ElectricalLightRoom>[];
    for (final face in faces) {
      final name = floor.roomMetaByKey(face.key)?.name.trim() ?? '';
      rooms.add(ElectricalLightRoom(face,
          name.isEmpty ? 'Комната ${rooms.length + 1}' : name,
          Set.unmodifiable(free[face]!), busy[face] ?? 0));
    }
    return ElectricalLightRooms._(List.unmodifiable(rooms), Set.unmodifiable(unplaced));
  }

  ElectricalLightRoom? at(Offset positionMm) {
    final hits = rooms.where((room) =>
        ElectricalRoomGeometry.contains(room.face.innerPolygon, positionMm));
    return hits.length == 1 ? hits.single : null;
  }
}

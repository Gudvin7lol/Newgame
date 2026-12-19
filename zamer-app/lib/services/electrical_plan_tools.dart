import 'dart:math' as math;
import 'dart:ui';

import '../models/models.dart';
import 'electrical_light_control_service.dart';
import 'electrical_mechanism_edit.dart';
import 'electrical_room_geometry.dart';
import 'geometry_service.dart';

/// Catalogue suggestions for drawing labels only. No ampacity or protection data.
abstract final class PlanCables {
  static const light = 'ВВГнг(А)-LS 3×1,5';
  static const socket = 'ВВГнг(А)-LS 3×2,5';
  static const data = 'U/UTP Cat 5e';
  static const tv = 'RG-6 75 Ом';
  static const power = [light, socket, 'ВВГнг(А)-LS 3×4', 'ВВГнг(А)-LS 3×6',
    'ВВГнг(А)-LS 5×2,5', 'ВВГнг(А)-LS 5×4'];
  static const signal = [data, 'U/UTP Cat 6', tv];
  static const all = [...power, ...signal];

  static String? suggest(ElectricalPoint p) {
    switch (p.type) {
      case ElectricalPointType.ceilingLight:
      case ElectricalPointType.wallLight:
      case ElectricalPointType.switchPoint: return light;
      case ElectricalPointType.socket: return socket;
      case ElectricalPointType.tvSocket: return tv;
      case ElectricalPointType.dataSocket: return data;
      case ElectricalPointType.frame:
        if (p.modules.contains(ElectricalModuleType.socket220)) return socket;
        if (p.modules.contains(ElectricalModuleType.data)) return data;
        if (p.modules.contains(ElectricalModuleType.tv)) return tv;
        return null;
      default: return null;
    }
  }

  static String forPair(ElectricalPoint a, ElectricalPoint b) {
    final values = [suggest(a), suggest(b)]..removeWhere((v) => v == null);
    return values.toSet().length == 1 ? values.first! : 'Не выбран';
  }
}

abstract final class PlanTools {
  static bool canPair(FloorPlan f, ElectricalPoint p) {
    if(f.electricalDesignDraft?.masters.containsKey(p.id)==true)return false;
    if (p.type != ElectricalPointType.switchPoint || p.modules.length != 1 ||
        p.modules.first != ElectricalModuleType.switch1 ||
        ElectricalLightControlService.pointInUse(f,p.id)) return false;
    final options = ElectricalLightControlService.options(p);
    return options.length == 1 && const {ElectricalLightControlKind.direct,
      ElectricalLightControlKind.twoWay}.contains(options.single.kind);
  }

  static void variant(ElectricalPoint p, String id) {
    ElectricalMechanismEdit.initialize(p);
    final old = p.mechanismRecords.single;
    ElectricalMechanismEdit.update(p,0,catalogId:id,label:old.label,group:old.group);
    p.deviceCatalogId = id;
  }

  static ElectricalLightGroup _withKeys(ElectricalLightGroup g,
      List<ElectricalLightControlRef> keys) => ElectricalLightGroup(
    id:g.id, name:g.name, pointId:keys.first.pointId, mechanismId:keys.first.mechanismId,
    channel:keys.first.channel, lightIds:g.lightIds, additionalControllers:keys.skip(1),relayId:g.relayId);

  static FloorPlan convert(FloorPlan floor, ElectricalPoint next, {String? partner}) {
    final f = FloorPlan.fromJson(floor.toJson());
    final g = f.lightGroups.where((g) => g.usesPoint(next.id)).single;
    final key = g.controllers.singleWhere((r) => r.pointId == next.id);
    f.electricalPoints[f.electricalPoints.indexWhere((p) => p.id == next.id)] =
      ElectricalPoint.fromJson(next.toJson());
    final keys = [key];
    if (partner != null) {
      final second = f.electricalPoints.singleWhere((p) => p.id == partner);
      if (partner == next.id || !canPair(f, second)) {
        throw const FormatException('Выбери свободный одноклавишный выключатель.');
      }
      variant(second, 'switch.twoWay');
      keys.add(ElectricalLightControlService.options(second).single.ref);
    }
    final updated = _withKeys(g,keys);
    final issue = ElectricalLightControlService.problem(f,updated);
    if (issue != null) throw FormatException(issue);
    f.lightGroups[f.lightGroups.indexOf(g)] = updated;
    return f;
  }

  static FloorPlan remove(FloorPlan floor, String id) {
    final f = FloorPlan.fromJson(floor.toJson());
    for (final g in [...f.lightGroups]) {
      if (g.lightIds.contains(id)) {
        final rest = g.lightIds.where((v) => v != id).toList();
        if (rest.isEmpty) { f.lightGroups.remove(g); }
        else { f.lightGroups[f.lightGroups.indexOf(g)] = g.withLights(rest); }
        continue;
      }
      if (!g.usesPoint(id)) continue;
      final rest = g.controllers.where((r) => r.pointId != id).toList();
      if (rest.isNotEmpty) {
        final replacement = _withKeys(g,rest);
        if (ElectricalLightControlService.problem(f,replacement) == null) {
          f.lightGroups[f.lightGroups.indexOf(g)] = replacement;
          continue;
        }
      }
      f.lightGroups.remove(g);
    }
    f.electricalRuns.removeWhere((r) => r.startPointId == id || r.endPointId == id);
    f.electricalDesignDraft?.masters.remove(id);
    f.electricalDesignDraft?.consumers.remove(id);
    f.electricalPoints.removeWhere((p) => p.id == id);
    return f;
  }

  /// One editable ceiling candidate per resolved room with electrical points.
  /// Avoid occupied symbols and avoid guessing a room in open geometry.
  static List<ElectricalPoint> boxes(FloorPlan floor,{Set<String>? targets, Set<String>? optimiseFor}) {
    final faces = GeometryService.roomFaces(floor);
    final taken = {for (final p in floor.electricalPoints) p.id};
    final result = <ElectricalPoint>[];
    final rooms = {for (final p in floor.electricalPoints)
        p.id: ElectricalRoomGeometry.roomFor(floor,p,faces)?.key};
    for (final (index,face) in faces.indexed) {
      final points = floor.electricalPoints.where((p) => rooms[p.id] == face.key).toList();
      if (targets==null && points.any((p) => p.type == ElectricalPointType.junctionBox)) continue;
      final loads = points.where((p) => (targets==null || targets.contains(p.id)) && const {
        ElectricalPointType.socket, ElectricalPointType.frame,
        ElectricalPointType.wallLight, ElectricalPointType.ceilingLight, ElectricalPointType.switchPoint,
        ElectricalPointType.appliance}.contains(p.type)).toList();
      final poly = face.innerPolygon;
      if (loads.isEmpty || poly.length < 3) continue;
      final xs = poly.map((p) => p.x), ys = poly.map((p) => p.y);
      final x0 = xs.reduce(math.min), y0 = ys.reduce(math.min);
      final w = xs.reduce(math.max)-x0, h = ys.reduce(math.max)-y0;
      final target = loads.fold<Offset>(Offset.zero,(v,p) => v + Offset(p.xMm,p.yMm)) / loads.length.toDouble();
      final ends=floor.electricalPoints.where((p)=>optimiseFor?.contains(p.id)==true).toList();
      var score = double.infinity;
      Offset? best;
      for (var ix=1; ix<16; ix++) {
        for (var iy=1; iy<16; iy++) {
          final pos = Offset((x0 + w*ix/16).roundToDouble(),(y0+h*iy/16).roundToDouble());
          if (!ElectricalRoomGeometry.contains(poly,pos)) continue;
          if ([...floor.electricalPoints,...result].any((p) =>
              (pos-Offset(p.xMm,p.yMm)).distance < math.min(730.0,math.min(w,h)*.36))) continue;
          var gap = double.infinity;
          for (var i=0;i<poly.length;i++) {
            final a=poly[i], b=poly[(i+1)%poly.length];
            final v=Offset(b.x-a.x,b.y-a.y), d=pos-Offset(a.x,a.y);
            if (v.distanceSquared < .01) continue;
            final t=((d.dx*v.dx+d.dy*v.dy)/v.distanceSquared).clamp(0.0,1.0).toDouble();
            gap=math.min(gap,(d-v*t).distance);
          }
          if (gap < math.min(300.0, math.min(w,h)*.18)) continue;
          // Every ceiling leg is orthogonal. Vertical lengths do not vary with XY.
          final value=ends.isEmpty?(target-pos).distance - gap*.15:
            ends.fold<double>(0,(sum,p)=>sum+(p.xMm-pos.dx).abs()+(p.yMm-pos.dy).abs());
          if (value<score) { score=value; best=pos; }
        }
      }
      if (best == null) continue;
      var n=index+1;
      while(taken.contains('junction-ceiling-$n') ||
          [...floor.electricalPoints,...result].any((p)=>p.label=='РК-$n')) { n++; }
      taken.add('junction-ceiling-$n');
      result.add(ElectricalPoint(id:'junction-ceiling-$n', type:ElectricalPointType.junctionBox,
        xMm:best.dx,yMm:best.dy,heightMm:floor.defaultHeightMm, deviceCatalogId:'box.ceiling',
        label:'РК-$n',circuit:'',modules:[ElectricalModuleType.blank]));
    }
    return result;
  }
}

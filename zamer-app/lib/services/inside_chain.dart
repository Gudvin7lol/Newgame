import 'dart:math' as math;

import '../models/models.dart';
import 'geometry_service.dart';
import 'survey_geometry.dart';
import 'room_interior_dimensions_service.dart';
import 'wall_limits.dart';

/// Open runs have no unambiguous inside until the last turn. Keep the
/// entered corners in mm, then solve the axes outside the bounded face.
/// The caller owns a snapshot and rolls the entire last gesture back on error.
class InsideChain {
  static const _tol = .001;

  static Vertex _p(FloorPlan f, String id) => SurveyGeometry.node(f, id);
  static double _cross(Vertex a, Vertex b) => SurveyGeometry.cross(a, b);
  static double _dot(Vertex a, Vertex b) => a.x*b.x + a.y*b.y;

  // Return a finished room only when the new edge completes an inside loop.
  static RoomFace? append(FloorPlan f, PlanWall added, {double? typedMm}) {
    if (typedMm != null && (!typedMm.isFinite || typedMm < minWallMm ||
        (f.wallLengthMm(added) - typedMm).abs() > _tol)) {
      throw StateError('Привязка изменит введённый размер. Проверьте угол.');
    }
    added.insideDraft = true;
    added.typedInsideMm = typedMm;
    if (f.nodeDegree(added.endNodeId) < 2) return null;
    final rooms = GeometryService.roomFaces(f);
    final hits = rooms.where((r) => r.edges.any((e) => e.wallId == added.id)).toList();
    if (hits.isEmpty) return null;
    final matches = hits.where((r) =>
        r.edges.every((e) => f.wallById(e.wallId)!.insideDraft)).toList();
    if (matches.length != 1) {
      // For a new partition between existing walls both ends are fixed.
      // Do not move an adjacent room or silently change a typed dimension.
      if (typedMm != null) {
        throw StateError('Общие стены уже закреплены. Для примыкания выберите «По осям».');
      }
      for (final face in hits) {
        for (final e in face.edges) {
          final wall = f.wallById(e.wallId)!;
          if (wall.typedInsideMm != null) {
            throw StateError('Нельзя сдвинуть соседнюю комнату. Проверьте замыкание по углам.');
          }
          wall.insideDraft = false;
        }
      }
      return null;
    }
    return _finish(f, matches.single);
  }

  static RoomFace _finish(FloorPlan floor, RoomFace room) {
    final n = room.edges.length;
    final vertices = [for (final id in room.nodeIds) _p(floor, id)];
    final walls = [for (final e in room.edges) floor.wallById(e.wallId)!];
    final ids = walls.map((w) => w.id).toSet();
    if (ids.length != n || room.nodeIds.toSet().length != n ||
        walls.any((w) => w.lockDirection || w.lockLength || w.isCurved ||
            w.openings.isNotEmpty || !w.thicknessMm.isFinite || w.thicknessMm <= 0) ||
        floor.electricalPoints.any((p) => ids.contains(p.wallId))) {
      throw StateError('Для замыкания по углам нужны свободные прямые стены.');
    }
    final fixed = <int>[
      for (var i = 0; i < n; i++) if (floor.nodeDegree(room.nodeIds[i]) > 2) i,
    ];
    if (fixed.length > 1) {
      throw StateError('Контур связан с другими стенами. Проверьте точки примыкания.');
    }
    final directions = <Vertex>[];
    final offsets = <Vertex>[];
    for (var i = 0; i < n; i++) {
      final v = vertices[(i+1)%n] - vertices[i];
      if (!v.magnitude.isFinite || v.magnitude < minAxisMm) {
        throw StateError('Углы совпали. Проверьте участок ${i+1}.');
      }
      final u = v * (1.0 / v.magnitude);
      directions.add(u);
      // roomFaces walks all bounded faces clockwise in screen coordinates,
      // including when the user measured counter-clockwise.
      offsets.add(vertices[i] + Vertex(u.y, -u.x) * (walls[i].thicknessMm / 2));
    }
    final axes = <Vertex>[];
    for (var i = 0; i < n; i++) {
      final j = (i+n-1)%n;
      final u = directions[j], v = directions[i], den = _cross(u,v);
      if (den.abs() < 1e-8) {
        if (_dot(u, v) <= 0 || (walls[j].thicknessMm-walls[i].thicknessMm).abs() > _tol) {
          throw StateError('Проверьте поворот и толщину у угла ${i+1}.');
        }
        axes.add(offsets[i]);
      } else {
        axes.add(offsets[j] + u * (_cross(offsets[i]-offsets[j], v)/den));
      }
    }
    final shift = fixed.isEmpty ? const Vertex(0.0,0.0) :
        vertices[fixed.single] - axes[fixed.single];
    for (var i = 0; i < n; i++) {
      final axis = axes[(i+1)%n] - axes[i];
      if (!axis.magnitude.isFinite || _dot(axis,directions[i]) < minAxisMm) {
        throw StateError('Толщина стен перекрывает участок ${i+1}. Уточните толщину или поворот.');
      }
      final p = axes[i] + shift;
      floor.nodeById(room.nodeIds[i])!..xMm = p.x..yMm = p.y;
    }
    // Do not let an offset cut through another wall, including a non-adjacent
    // side of this room. A single shared endpoint is allowed.
    for (final w in walls) {
      final a = _p(floor,w.startNodeId), b = _p(floor,w.endNodeId);
      for (final other in floor.walls) {
        if (w.id == other.id) continue;
        final c = _p(floor,other.startNodeId), d = _p(floor,other.endNodeId);
        final share = w.startNodeId == other.startNodeId || w.startNodeId == other.endNodeId ||
            w.endNodeId == other.startNodeId || w.endNodeId == other.endNodeId;
        if (_conflict(a,b,c,d,share)) {
          throw StateError('После учёта толщины стены пересекаются. Проверьте углы.');
        }
      }
    }
    final after = GeometryService.roomFaces(floor).where((r) => r.key == room.key);
    if (after.length != 1) throw StateError('Не удалось сохранить внутренний контур.');
    final result = after.single;
    final typed = <String,double>{};
    for (var i = 0; i < n; i++) {
      final index = result.nodeIds.indexOf(room.nodeIds[i]);
      if (index < 0 || result.innerPolygon[index].distanceTo(vertices[i]+shift) > _tol) {
        throw StateError('Не удалось точно построить угол ${i+1}. Проверьте форму комнаты.');
      }
      final value = walls[i].typedInsideMm;
      if (value != null) {
        final length = vertices[i].distanceTo(vertices[(i+1)%n]);
        if ((value-length).abs() > _tol) {
          throw StateError('Размер изменился. Проверьте стену ${i+1}.');
        }
        typed[walls[i].id] = value;
      }
    }
    final lines = SurveyLine.lines(result);
    final corners = RoomInteriorDimensionsService.forFace(result);
    for (final l in lines.take(corners.length)) {
      final k = corners[l.i].startEdgeIndex;
      final value = typed[result.edges[k].wallId];
      if (value != null && (value-l.mm).abs() < _tol &&
          corners[l.i].endEdgeIndex == (k+1)%n) {
        l.record(floor, value, DimensionSource.manual);
      }
    }
    for (final w in walls) {
      w.insideDraft = false;
      w.typedInsideMm = null;
    }
    return result;
  }

  static bool _conflict(Vertex a, Vertex b, Vertex c, Vertex d, bool shared) {
    final u=b-a, v=d-c, det=_cross(u,v);
    if (det.abs() < 1e-8*u.magnitude*v.magnitude) {
      if (_cross(c-a,u).abs() > _tol*u.magnitude) return false;
      final axis=u*(1.0/u.magnitude);
      final x=_dot(c-a,axis), y=_dot(d-a,axis);
      return math.min(u.magnitude,math.max(x,y))-math.max(0.0,math.min(x,y)) > _tol;
    }
    if (shared) return false;
    final t=_cross(c-a,v)/det, s=_cross(c-a,u)/det;
    return t >= -1e-8 && t <= 1+1e-8 && s >= -1e-8 && s <= 1+1e-8;
  }
}

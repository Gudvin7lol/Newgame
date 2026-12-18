import 'dart:math' as math;
import 'package:flutter/painting.dart';
import '../models/models.dart';
import 'geometry_service.dart';

/// Derived reference geometry, not an accepted mounting datum.
class ElectricalRoomGeometry {
  static bool contains(List<math.Point<double>> polygon, Offset p) {
    var inside = false;
    for (var i = 0, j = polygon.length - 1; i < polygon.length; j = i++) {
      final a = polygon[i], b = polygon[j];
      if ((a.y > p.dy) != (b.y > p.dy) &&
          p.dx < (b.x-a.x)*(p.dy-a.y)/(b.y-a.y)+a.x) inside = !inside;
    }
    return inside;
  }

  /// Positive side follows the existing wall normal (-dy, dx).
  static Offset? sideNormal(FloorPlan floor, ElectricalPoint point) {
    if (point.wallId == null || point.wallSide.abs() != 1) return null;
    final wall = floor.wallById(point.wallId!);
    if (wall == null || wall.isCurved) return null;
    final a = floor.nodeById(wall.startNodeId), b = floor.nodeById(wall.endNodeId);
    if (a == null || b == null) return null;
    final v = Offset(b.xMm-a.xMm,b.yMm-a.yMm);
    if (v.distance < 1) return null;
    return Offset(-v.dy,v.dx)/v.distance*point.wallSide.toDouble();
  }

  /// Display-only displacement; canonical coordinates remain on the wall axis.
  static Offset markerOffset(FloorPlan floor, ElectricalPoint point, double scale) {
    final normal = sideNormal(floor, point);
    final wall = point.wallId == null ? null : floor.wallById(point.wallId!);
    if (normal == null || wall == null || !scale.isFinite || scale <= 0 ||
        !wall.thicknessMm.isFinite || wall.thicknessMm < 0) return Offset.zero;
    return normal * math.max(16.0, wall.thicknessMm * scale / 2 + 12);
  }

  /// Pick the displayed face marker first. Retain the axis as a fallback.
  static ElectricalPoint? hitMarker(FloorPlan floor, Iterable<ElectricalPoint> points,
      Offset worldMm, double scale, double radiusPx, {String? selectedId}) {
    if (!scale.isFinite || scale <= 0) return null;
    ElectricalPoint? best;
    double bestDistance = radiusPx;
    for (final p in points) {
      final center = Offset(p.xMm,p.yMm) * scale;
      final distance = (worldMm * scale - center - markerOffset(floor,p,scale)).distance;
      if (distance < bestDistance || (distance == bestDistance && p.id == selectedId)) {
        best = p; bestDistance = distance;
      }
    }
    if (best != null) return best;
    bestDistance = radiusPx;
    for (final p in points) {
      final distance = (worldMm - Offset(p.xMm,p.yMm)).distance * scale;
      if (distance < bestDistance || (distance == bestDistance && p.id == selectedId)) {
        best = p; bestDistance = distance;
      }
    }
    return best;
  }

  static RoomFace? roomFor(FloorPlan floor, ElectricalPoint point, List<RoomFace> faces) {
    var pos = Offset(point.xMm,point.yMm);
    if (point.wallId != null) {
      final wall = floor.wallById(point.wallId!);
      final normal = sideNormal(floor,point);
      if (wall == null || normal == null) return null;
      final a = floor.nodeById(wall.startNodeId);
      final b = floor.nodeById(wall.endNodeId);
      if (a == null || b == null) return null;
      final start = Offset(a.xMm,a.yMm);
      final v = Offset(b.xMm-a.xMm,b.yMm-a.yMm);
      final u = v/v.distance;
      final projection = (pos-start).dx*u.dx+(pos-start).dy*u.dy;
      final along = (point.wallOffsetMm ?? projection).clamp(0.0,v.distance).toDouble();
      // Probe just inside the selected side; don't guess the opposite room.
      pos = start+u*along+normal*(wall.thicknessMm/2+25);
    }
    final matches = faces.where((f) =>
      (point.wallId == null || f.edges.any((e) => e.wallId == point.wallId)) &&
      contains(f.innerPolygon,pos)).toList();
    return matches.length == 1 ? matches.single : null;
  }

  static String? roomId(FloorPlan floor, ElectricalPoint point, List<RoomFace> faces) {
    final face = roomFor(floor,point,faces);
    return face == null ? null : floor.roomMetaByKey(face.key)?.id ?? face.key;
  }

  /// Nearest perpendicular distances to two independent wall directions.
  /// Only projections landing on the actual finite wall segment are used.
  static List<Offset> lightBases(FloorPlan floor, ElectricalPoint point) {
    if ((point.type != ElectricalPointType.ceilingLight &&
        point.type != ElectricalPointType.junctionBox) || point.wallId != null) return [];
    final room = roomFor(floor,point,GeometryService.roomFaces(floor));
    if (room == null) return [];
    final center = Offset(point.xMm,point.yMm);
    final polygon = room.innerPolygon;
    final candidates = <({Offset foot,Offset direction,double distance})>[];
    for (var i=0;i<polygon.length;i++) {
      final a = Offset(polygon[i].x,polygon[i].y);
      final b = Offset(polygon[(i+1)%polygon.length].x,polygon[(i+1)%polygon.length].y);
      final v=b-a;
      if (v.distance < 1) continue;
      final u=v/v.distance;
      final d=center-a;
      final along=d.dx*u.dx+d.dy*u.dy;
      if (along<0 || along>v.distance) continue;
      final foot=a+u*along;
      if ((center-foot).distance<1) continue;
      // Avoid references through a concave void.
      if (![.25,.5,.75].every((t)=>contains(polygon,Offset.lerp(center,foot,t)!))) continue;
      candidates.add((foot:foot,direction:u,distance:(center-foot).distance));
    }
    candidates.sort((a,b)=>a.distance.compareTo(b.distance));
    if (candidates.isEmpty) return [];
    final first=candidates.first;
    final second=candidates.skip(1).where((c)=>
        (first.direction.dx*c.direction.dx+first.direction.dy*c.direction.dy).abs()<.05).firstOrNull;
    return [first.foot,if(second!=null)second.foot];
  }
}

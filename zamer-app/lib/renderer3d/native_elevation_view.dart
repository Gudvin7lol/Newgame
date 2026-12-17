import 'dart:math' as math;
import '../models/models.dart';
import '../services/geometry_service.dart';

/// An exact orthographic camera for a straight interior wall face.
/// Width and origin use the same finished-face segment as the CAD elevation.
abstract final class NativeElevationView {
  static Map<String, dynamic> fromWall(FloorPlan floor, RoomFace face,
      ElevationRun run, double height) {
    if (run.isCurved || run.edges.length != 1) {
      throw ArgumentError('Для криволинейной стены нужна развёртка по дуге');
    }
    final edge = run.edges.single;
    final i = face.edges.indexWhere((candidate) =>
        candidate.wallId == edge.wallId &&
        candidate.fromNodeId == edge.fromNodeId &&
        candidate.toNodeId == edge.toNodeId);
    final polygon = face.innerPolygon;
    if (i < 0 || polygon.length < 3 || polygon.length != face.edges.length ||
        !height.isFinite || height <= 0 ||
        polygon.any((p) => !p.x.isFinite || !p.y.isFinite)) {
      throw StateError('Не найден внутренний контур стены');
    }
    final a = polygon[i], b = polygon[(i+1)%polygon.length];
    final dx = b.x-a.x, dy = b.y-a.y;
    final length = math.sqrt(dx*dx+dy*dy);
    if (!length.isFinite || length < 1 || !height.isFinite) {
      throw StateError('Некорректный размер стены');
    }
    final rx=dx/length, ry=dy/length;
    var signedArea=0.0;
    for (var k=0;k<polygon.length;k++) {
      final p=polygon[k],q=polygon[(k+1)%polygon.length];
      signedArea+=p.x*q.y-q.x*p.y;
    }
    if (!signedArea.isFinite || signedArea.abs() < 1) {
      throw StateError('Некорректная площадь внутреннего контура');
    }
    final side=signedArea>=0?1.0:-1.0;
    final nx=-ry*side, ny=rx*side;
    final cx=(a.x+b.x)*.5, cy=(a.y+b.y)*.5;
    // Intersect the inward ray with other room boundaries. A local cutaway
    // excludes foreground furniture farther than 1.5 m from the wall.
    var distance=double.infinity;
    for (var k=0;k<polygon.length;k++) {
      if(k==i)continue;
      final p=polygon[k],q=polygon[(k+1)%polygon.length];
      final sx=q.x-p.x,sy=q.y-p.y;
      final det=nx*sy-ny*sx;
      if(det.abs()<1e-8)continue;
      final px=p.x-cx,py=p.y-cy;
      final t=(px*sy-py*sx)/det, u=(px*ny-py*nx)/det;
      if(t>1&&u>=0&&u<=1)distance=math.min(distance,t);
    }
    final wall=floor.wallById(edge.wallId);
    if (wall == null || !wall.thicknessMm.isFinite || wall.thicknessMm <= 0) {
      throw StateError('Некорректная толщина стены');
    }
    return {
      'center':[cx,cy], 'right':[rx,ry], 'inward':[nx,ny],
      'width':length,'height':height,
      'cutDepth':math.max(30.0,math.min(1500.0,distance-40)),
      'backDepth':wall.thicknessMm+30,
    };
  }
}

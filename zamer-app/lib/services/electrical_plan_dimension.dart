import 'package:flutter/painting.dart';
import '../models/models.dart';
import 'electrical_datum_assignment_service.dart';
import 'electrical_mounting_service.dart';
import 'electrical_wall_face_service.dart';
import 'electrical_room_geometry.dart';
import 'electrical_wall_datum_service.dart';
import 'geometry_service.dart';

/// A dimension is derived from saved references, never from screen pixels.
class ElectricalPlanDimension {
  const ElectricalPlanDimension({required this.base, required this.center,
    required this.distanceMm, required this.heightMm, required this.baseName,
    required this.finished, this.problem, this.preview = false});
  final Offset base, center;
  final double distanceMm, heightMm;
  final String baseName;
  final bool finished;
  final bool preview;
  final String? problem;

  /// Read-only axis reference for unassigned wall points. No finished corner
  /// is inferred and no datum or mounting record is created.
  static ElectricalPlanDimension? axisPreview(FloorPlan floor, ElectricalPoint point) {
    if (point.mounting != null || point.datumAssignment != null ||
        point.wallId == null || !point.xMm.isFinite || !point.yMm.isFinite ||
        !point.heightMm.isFinite || point.heightMm < 0 ||
        (point.wallSide != 1 && point.wallSide != -1)) return null;
    final wall = floor.wallById(point.wallId!);
    if (wall == null || wall.isCurved || wall.demolition) return null;
    final a = floor.nodeById(wall.startNodeId);
    final b = floor.nodeById(wall.endNodeId);
    if (a == null || b == null) return null;
    final start = Offset(a.xMm, a.yMm), end = Offset(b.xMm, b.yMm);
    final length = (end - start).distance;
    if (!length.isFinite || length < 1) return null;
    final unit = (end - start) / length;
    final center = Offset(point.xMm, point.yMm);
    final delta = center - start;
    final u = delta.dx * unit.dx + delta.dy * unit.dy;
    if (u < 0 || u > length || (center - (start + unit * u)).distance > 1 ||
        (point.wallOffsetMm != null &&
          (!point.wallOffsetMm!.isFinite || (point.wallOffsetMm! - u).abs() > 1))) return null;
    final fromStart = u <= length - u;
    return ElectricalPlanDimension(
      base: fromStart ? start : end, center: center,
      distanceMm: fromStart ? u : length - u,
      heightMm: point.heightMm,
      baseName: fromStart ? 'Начало стены · ось' : 'Конец стены · ось',
      finished: false, preview: true,
    );
  }

  /// Nearest actual corner of the selected room face, not the wall-axis node.
  /// If finish information is incomplete, report the structural inner face.
  static ElectricalPlanDimension? roomCornerPreview(FloorPlan floor, ElectricalPoint point) {
    final wall = point.wallId == null ? null : floor.wallById(point.wallId!);
    final normal = ElectricalRoomGeometry.sideNormal(floor, point);
    if (wall == null || normal == null || wall.demolition) return null;
    final startNode = floor.nodeById(wall.startNodeId);
    final endNode = floor.nodeById(wall.endNodeId);
    if (startNode == null || endNode == null) return null;
    final start = Offset(startNode.xMm,startNode.yMm);
    final vector = Offset(endNode.xMm,endNode.yMm)-start;
    final length = vector.distance;
    if (!length.isFinite || length < 1) return null;
    final unit = vector/length;
    final axis = Offset(point.xMm,point.yMm);
    final u = (axis-start).dx*unit.dx+(axis-start).dy*unit.dy;
    if (!u.isFinite || u<0 || u>length || (axis-start-unit*u).distance>1) return null;
    final room = ElectricalRoomGeometry.roomFor(floor,point,GeometryService.roomFaces(floor));
    if (room == null || room.edges.length != room.innerPolygon.length) return null;
    final edges = room.edges;
    final index = edges.indexWhere((e)=>e.wallId==wall.id &&
        (e.fromNodeId==wall.startNodeId?1:-1)==point.wallSide);
    if (index<0) return null;
    final count=edges.length;
    final face = room.innerPolygon;
    final center = axis+normal*(wall.thicknessMm/2);
    final candidates=<ElectricalPlanDimension>[];
    final ownFinish=ElectricalWallFaceService.saved(wall,point.wallSide);
    ElectricalWallDatumCatalog? catalog;
    if(ownFinish!=null){
      try{catalog=ElectricalWallDatumService.catalog(floor,wall.id,point.wallSide);}
      on FormatException{catalog=null;}
    }
    for(final isStart in [true,false]){
      final j=isStart?index:(index+1)%count;
      final neighbour=edges[isStart?(index-1+count)%count:(index+1)%count];
      final nw=floor.wallById(neighbour.wallId);
      if(nw==null || nw.isCurved || nw.demolition) continue;
      final na=floor.nodeById(neighbour.fromNodeId), nb=floor.nodeById(neighbour.toNodeId);
      if(na==null||nb==null) continue;
      final nv=Offset(nb.xMm-na.xMm,nb.yMm-na.yMm);
      if(nv.distance<1 || (unit.dx*nv.dy-unit.dy*nv.dx).abs()/nv.distance<.05) continue;
      final corner=Offset(face[j].x,face[j].y);
      final along=(corner-start).dx*unit.dx+(corner-start).dy*unit.dy;
      if(!along.isFinite || (corner-center-unit*(along-u)).distance>1)continue;
      final neighbourSide=neighbour.fromNodeId==nw.startNodeId?1:-1;
      final joint=isStart?edges[index].fromNodeId:edges[index].toNodeId;
      final id='corner:$joint:${nw.id}:$neighbourSide';
      final finished=catalog?.datums.where((v)=>v.id==id && v.finishedReference).firstOrNull;
      if(finished!=null && ownFinish!=null){
        final shift=normal*(wall.thicknessMm/2+ownFinish.thicknessMm);
        candidates.add(ElectricalPlanDimension(base:start+unit*finished.uMm+shift,
          center:axis+shift,distanceMm:(finished.uMm-u).abs(),heightMm:point.heightMm,
          baseName:'Угол · чистовой',finished:true,preview:true));
      }else{
        candidates.add(ElectricalPlanDimension(base:corner,center:center,
          distanceMm:(along-u).abs(),heightMm:point.heightMm,
          baseName:'Угол · черновой',finished:false,preview:true));
      }
    }
    candidates.sort((a,b)=>a.distanceMm.compareTo(b.distanceMm));
    return candidates.firstOrNull;
  }

  static ElectricalPlanDimension? resolve(FloorPlan floor, ElectricalPoint point) {
    final assignment = point.datumAssignment;
    final mounting = point.mounting;
    if (assignment == null && mounting == null) return null;
    final center = Offset(point.xMm, point.yMm);
    final issue = assignment != null
        ? ElectricalDatumAssignmentService.problem(floor, point)
        : ElectricalMountingService.problem(floor, point);
    if (issue != null) return ElectricalPlanDimension(base: center,
      center: center, distanceMm: 0, heightMm: point.heightMm,
      baseName: 'Привязка устарела', finished: assignment != null, problem: issue);
    if (assignment != null) {
      final wall = floor.wallById(assignment.wallId)!;
      final a = floor.nodeById(wall.startNodeId)!;
      final b = floor.nodeById(wall.endNodeId)!;
      final unit = Offset(b.xMm - a.xMm, b.yMm - a.yMm) /
          floor.wallLengthMm(wall);
      final finish = ElectricalWallFaceService.saved(wall, assignment.wallSide);
      final shift = Offset(-unit.dy, unit.dx) * assignment.wallSide.toDouble() *
          (wall.thicknessMm / 2 + (finish?.thicknessMm ?? 0));
      return ElectricalPlanDimension(
        base: Offset(a.xMm, a.yMm) + unit * assignment.datumUMm + shift,
        center: Offset(a.xMm, a.yMm) + unit * assignment.pointUMm + shift,
        distanceMm: assignment.fromDatumMm.abs(), heightMm: point.heightMm,
        baseName: assignment.datumTitle, finished: true);
    }
    final pos = ElectricalMountingService.resolve(floor, mounting!);
    return ElectricalPlanDimension(base: Offset(pos.datumXMm, pos.datumYMm),
      center: Offset(pos.xMm, pos.yMm), distanceMm: mounting.distanceMm,
      heightMm: point.heightMm, baseName: mounting.datumName, finished: false);
  }
}

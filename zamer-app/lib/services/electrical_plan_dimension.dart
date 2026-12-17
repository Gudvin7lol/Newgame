import 'package:flutter/painting.dart';
import '../models/models.dart';
import 'electrical_datum_assignment_service.dart';
import 'electrical_mounting_service.dart';
import 'electrical_wall_face_service.dart';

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

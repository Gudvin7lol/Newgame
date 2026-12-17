import '../models/models.dart';
import '../models/electrical_mounting.dart';
import 'electrical_mounting_service.dart';
import 'electrical_datum_assignment_service.dart';
import 'electrical_frame_geometry.dart';

/// Atomic proposal on a detached floor. All target positions are changed
/// before checking collisions; no intermediate arrangement is validated.
class ElectricalBatchEdit {
  static bool supports(ElectricalPoint p) => p.wallId != null &&
      (p.type == ElectricalPointType.socket ||
       p.type == ElectricalPointType.switchPoint ||
       p.type == ElectricalPointType.tvSocket ||
       p.type == ElectricalPointType.dataSocket ||
       p.type == ElectricalPointType.frame);

  static FloorPlan height(FloorPlan floor, Set<String> ids, double heightMm) {
    if (ids.isEmpty || !heightMm.isFinite || heightMm < 0) {
      throw const FormatException('Выбери точки и корректную высоту.');
    }
    final copy = FloorPlan.fromJson(floor.toJson());
    final points = copy.electricalPoints.where((p) => ids.contains(p.id)).toList();
    if (points.length != ids.length ||
        points.map((p) => p.id).toSet().length != ids.length) {
      throw const FormatException('Состав выбранных точек изменился.');
    }
    for (final p in points) {
      if (!supports(p)) throw FormatException('Точка ${p.id}: групповая высота недоступна.');
      final wall = copy.wallById(p.wallId!);
      if (wall == null) throw FormatException('Точка ${p.id}: стена удалена.');
      final station = ElectricalFrameGeometry.stationFor(copy,p);
      final limit = wall.heightOverrideMm ?? copy.defaultHeightMm;
      if (station == null || !limit.isFinite || heightMm > limit) {
        throw FormatException('Точка ${p.id}: проверь привязку и высоту стены.');
      }
      final m = p.mounting;
      final datum = p.datumAssignment;
      if (m != null && ElectricalMountingService.problem(copy,p) != null ||
          datum != null && ElectricalDatumAssignmentService.problem(copy,p) != null) {
        throw FormatException('Точка ${p.id}: сначала обнови монтажную базу.');
      }
      if ((p.heightMm - heightMm).abs() < .001) continue;
      if (m != null) {
        ElectricalMountingService.apply(copy,p,ElectricalMounting(
          wallId:m.wallId,datumNodeId:m.datumNodeId,datumName:m.datumName,
          datumInsetMm:m.datumInsetMm,distanceMm:m.distanceMm,
          heightAboveFinishedFloorMm:heightMm,wallSide:m.wallSide,
          geometrySnapshot:m.geometrySnapshot,source:m.source,
          finishedFloorAboveSlabMm:m.finishedFloorAboveSlabMm,
          measurementUncertaintyMm:m.measurementUncertaintyMm));
      } else {
        p.heightMm=heightMm;
      }
      if (datum != null) {
        p.datumAssignment=ElectricalDatumAssignmentService.prepare(
          copy,p.id,datum.wallId,datum.wallSide,datum.datumId);
      }
    }
    // Check the final arrangement, not the order of selection.
    for (final p in points) {
      final wall=copy.wallById(p.wallId!)!;
      final u=ElectricalFrameGeometry.stationFor(copy,p)!;
      final halfW=ElectricalFrameGeometry.halfWidthMm(p);
      final halfH=ElectricalFrameGeometry.halfHeightMm(p);
      final limit=wall.heightOverrideMm ?? copy.defaultHeightMm;
      if (u-halfW<0 || u+halfW>copy.wallLengthMm(wall) ||
          p.heightMm-halfH<0 || p.heightMm+halfH>limit) {
        throw FormatException('Точка ${p.id}: габарит выходит за стену.');
      }
      for (final o in wall.openings) {
        if (u-halfW<o.offsetFromStartMm+o.widthMm &&
            u+halfW>o.offsetFromStartMm &&
            p.heightMm-halfH<o.sillHeightMm+o.heightMm &&
            p.heightMm+halfH>o.sillHeightMm) {
          throw FormatException('Точка ${p.id}: пересечение с проёмом ${o.id}.');
        }
      }
      final frameIssue=ElectricalFrameGeometry.placementIssue(copy,p) ??
          ElectricalFrameGeometry.conflictWithFrames(copy,p);
      if (frameIssue!=null) throw FormatException(frameIssue);
      for (final other in copy.electricalPoints) {
        if (other.id==p.id || other.wallId!=p.wallId ||
            other.wallSide!=p.wallSide || !supports(other)) continue;
        final v=ElectricalFrameGeometry.stationFor(copy,other);
        if (v==null) continue;
        if ((u-v).abs()<halfW+ElectricalFrameGeometry.halfWidthMm(other) &&
            (p.heightMm-other.heightMm).abs()<halfH+ElectricalFrameGeometry.halfHeightMm(other)) {
          throw FormatException('Точки ${p.id} и ${other.id} пересекаются.');
        }
      }
    }
    return copy;
  }
}

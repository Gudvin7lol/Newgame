import '../models/models.dart';
import '../models/electrical_mounting.dart';
import 'electrical_mounting_service.dart';
import 'electrical_datum_assignment_service.dart';
import 'electrical_frame_geometry.dart';
import 'electrical_mechanism_edit.dart';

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
    _validate(copy, points);
    return copy;
  }

  /// All selected devices must be on the same oriented wall face.
  static List<ElectricalPoint> _ordered(FloorPlan floor, Set<String> ids) {
    final points = floor.electricalPoints.where((p) => ids.contains(p.id)).toList();
    if (points.isEmpty || points.length != ids.length ||
        points.map((p) => p.id).toSet().length != ids.length) {
      throw const FormatException('Выбор точек изменился.');
    }
    final first = points.first;
    for (final p in points) {
      if (!supports(p) || p.wallId != first.wallId || p.wallSide != first.wallSide ||
          ElectricalFrameGeometry.stationFor(floor,p) == null) {
        throw const FormatException('Выбери механизмы на одной стороне прямой стены.');
      }
      if ((p.mounting != null && ElectricalMountingService.problem(floor,p) != null) ||
          (p.datumAssignment != null && ElectricalDatumAssignmentService.problem(floor,p) != null)) {
        throw FormatException('Точка ${p.id}: обнови монтажную базу.');
      }
    }
    points.sort((a,b) {
      final order = ElectricalFrameGeometry.stationFor(floor,a)!
          .compareTo(ElectricalFrameGeometry.stationFor(floor,b)!);
      return order == 0 ? a.id.compareTo(b.id) : order;
    });
    return points;
  }

  static void _move(FloorPlan floor, ElectricalPoint p, double station) {
    final wall = floor.wallById(p.wallId!)!;
    final length = floor.wallLengthMm(wall);
    if (!station.isFinite || station < 0 || station > length) {
      throw FormatException('Точка ${p.id}: центр вне стены.');
    }
    final a = floor.nodeById(wall.startNodeId)!;
    final b = floor.nodeById(wall.endNodeId)!;
    final m = p.mounting;
    final datum = p.datumAssignment;
    if (m != null) {
      final distance = m.datumNodeId == wall.startNodeId
          ? station - m.datumInsetMm : length - station - m.datumInsetMm;
      ElectricalMountingService.apply(floor,p,ElectricalMounting(
        wallId:m.wallId,datumNodeId:m.datumNodeId,datumName:m.datumName,
        datumInsetMm:m.datumInsetMm,distanceMm:distance,
        heightAboveFinishedFloorMm:p.heightMm,wallSide:m.wallSide,
        geometrySnapshot:m.geometrySnapshot,source:m.source,
        finishedFloorAboveSlabMm:m.finishedFloorAboveSlabMm,
        measurementUncertaintyMm:m.measurementUncertaintyMm));
    } else {
      p.wallOffsetMm=station;
      p.xMm=a.xMm+(b.xMm-a.xMm)*station/length;
      p.yMm=a.yMm+(b.yMm-a.yMm)*station/length;
    }
    if (datum != null) {
      p.datumAssignment=ElectricalDatumAssignmentService.prepare(
        floor,p.id,datum.wallId,datum.wallSide,datum.datumId);
    }
  }

  /// Preserve the first station, the point order and each mounting height.
  static FloorPlan distribute(FloorPlan floor, Set<String> ids, double pitchMm) {
    if (ids.length < 2 || !pitchMm.isFinite || pitchMm <= 0) {
      throw const FormatException('Нужно не менее двух точек и положительный шаг.');
    }
    final copy=FloorPlan.fromJson(floor.toJson());
    final points=_ordered(copy,ids);
    final start=ElectricalFrameGeometry.stationFor(copy,points.first)!;
    for (var i=0;i<points.length;i++) {
      if (i==0) continue;
      _move(copy,points[i],start+i*pitchMm);
    }
    _validate(copy,points);
    return copy;
  }

  /// Copy physical mechanism geometry only, with fresh identities. No links,
  /// assigned circuit labels, loads or measured mounting evidence are cloned.
  static FloorPlan duplicate(FloorPlan floor, Set<String> ids, double offsetMm,
      String Function(int index) makeId) {
    if (!offsetMm.isFinite || offsetMm.abs()<.001) {
      throw const FormatException('Введи ненулевое смещение вдоль оси стены.');
    }
    final copy=FloorPlan.fromJson(floor.toJson());
    final originals=_ordered(copy,ids);
    final created=<ElectricalPoint>[];
    final used=copy.electricalPoints.map((p)=>p.id).toSet();
    for(var i=0;i<originals.length;i++){
      final original=originals[i];
      final id=makeId(i);
      if(id.trim().isEmpty || !used.add(id)) {
        throw const FormatException('Не удалось создать уникальные точки.');
      }
      final raw=original.toJson()
        ..['id']=id
        ..['mounting']=null
        ..remove('datumAssignment')
        ..['circuit']=''
        ..['powerW']=0.0;
      final p=ElectricalPoint.fromJson(raw);
      ElectricalMechanismEdit.clearAssignments(p);
      _move(copy,p,ElectricalFrameGeometry.stationFor(copy,original)!+offsetMm);
      copy.electricalPoints.add(p);
      created.add(p);
    }
    _validate(copy,created);
    return copy;
  }

  static void _validate(FloorPlan copy, List<ElectricalPoint> points) {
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
  }
}

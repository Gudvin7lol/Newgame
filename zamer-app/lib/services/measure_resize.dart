import '../models/models.dart';
import 'geometry_service.dart';
import 'node_move_constraint_service.dart';
import 'room_interior_dimensions_service.dart';
import 'survey_geometry.dart';
import 'wall_limits.dart';

/// A selected room dimension may span several collinear wall segments.
class MeasureSpan {
  const MeasureSpan(this.a, this.b, this.mm, this.faceKey, this.label);
  final String a, b, label;
  final double mm;
  final String? faceKey;

  static List<MeasureSpan> choices(FloorPlan f, PlanWall w) {
    final items = <MeasureSpan>[];
    if (!w.isCurved) {
      for (final face in GeometryService.roomFaces(f)) {
        final i = face.edges.indexWhere((e) => e.wallId == w.id);
        if (i < 0) continue;
        final n = face.edges.length;
        for (final d in RoomInteriorDimensionsService.forFace(face)) {
          final first = d.startEdgeIndex, last = d.endEdgeIndex;
          if ((i-first)%n >= (last-first)%n) continue;
          final room = f.roomMetaByKey(face.key)?.name ?? 'Комната ${items.length+1}';
          items.add(MeasureSpan(face.nodeIds[first], face.nodeIds[last],
              d.lengthMm, face.key, 'Внутри · $room'));
        }
      }
    }
    items.add(MeasureSpan(w.startNodeId, w.endNodeId, f.wallLengthMm(w), null,
        w.insideDraft ? 'От угла до угла' : 'По оси участка'));
    return items;
  }
}

class ResizePreview {
  const ResizePreview(this.floor, this.message);
  final FloorPlan? floor;
  final String message;
  bool get valid => floor != null;

  // Move the entire perpendicular run, including T branches. Everything
  // is checked on a detached floor before one undoable editor transaction.
  static ResizePreview build(FloorPlan source, MeasureSpan span,
      double target, bool keepA) {
    ResizePreview reject(String message) => ResizePreview(null, message);
    if (!target.isFinite || target < minWallMm || target > 100000) {
      return reject('Укажите длину от 1 мм до 100 м');
    }
    final fixedId = keepA ? span.a : span.b;
    final movingId = keepA ? span.b : span.a;
    final fixed = SurveyGeometry.node(source, fixedId);
    final moving = SurveyGeometry.node(source, movingId);
    final line = moving - fixed;
    if (line.magnitude < minAxisMm || (line.x.abs() > .001 && line.y.abs() > .001)) {
      return reject('Для косой стены откройте «Обмер» и задайте диагонали.');
    }
    final delta = target - span.mm;
    if (delta.abs() < .001) return reject('Размер не изменился');
    final shift = line * (delta / line.magnitude);
    final destination = moving + shift;
    final f = FloorPlan.fromJson(source.toJson());
    // Resolve the shared coordinate first, before checking opening offsets.
    final ids = <String>{movingId};
    final stack = [movingId];
    while (stack.isNotEmpty) {
      final id = stack.removeLast();
      for (final w in f.walls) {
        if (w.startNodeId != id && w.endNodeId != id) continue;
        final next = w.startNodeId == id ? w.endNodeId : w.startNodeId;
        final v = SurveyGeometry.node(f,next) - SurveyGeometry.node(f,id);
        if ((line.x.abs() > .001 ? v.x : v.y).abs() <= .5 && ids.add(next)) {
          stack.add(next);
        }
      }
    }
    if (ids.contains(fixedId)) return reject('Оба конца связаны одной осью');
    final affected = <int>[], movedOpenings = <String>[];
    for (final (index,w) in f.walls.indexed) {
      final start = ids.contains(w.startNodeId), end = ids.contains(w.endNodeId);
      if (!start && !end) continue;
      affected.add(index+1);
      if (w.lockLength && start != end) return reject('Зафиксирована длина стены №${index+1}');
      if (w.isCurved) return reject('К узлу примыкает дуга №${index+1}');
      final a = SurveyGeometry.node(f,w.startNodeId);
      final v = SurveyGeometry.node(f,w.endNodeId)-a;
      if (v.magnitude < minAxisMm) return reject('Проверьте стену №${index+1}');
      if (start && end) {
        for (final o in w.openings) {
          movedOpenings.add('${o.type == OpeningType.door ? "дверь" : "окно"} на стене №${index+1}');
        }
      } else if (start) {
        final along = (shift.x*v.x + shift.y*v.y)/v.magnitude;
        for (final o in w.openings) {
          o.offsetFromStartMm -= along;
          if (o.offsetFromStartMm.abs() < .001) o.offsetFromStartMm = 0;
        }
        // A re-anchored electrical device needs a separate offset edit.
        if (along.abs() > .001 && f.electricalPoints.any((p) => p.wallId == w.id)) {
          return reject('На стене №${index+1} есть электроточки. Закрепите её начало.');
        }
      }
      if (w.insideDraft && start != end && w.typedInsideMm != null) {
        w.typedInsideMm = (v + shift * (end ? 1.0 : -1.0)).magnitude;
      }
    }
    final move = NodeMoveConstraintService.evaluate(f, nodeId: movingId, destination: destination);
    if (!move.isValid) return reject(move.message ?? 'Проверьте примыкания');
    NodeMoveConstraintService.apply(f,move);
    final conflict = SurveyGeometry.lockConflict(source, f);
    if (conflict != null) return reject(conflict);
    if (SurveyGeometry.node(f,fixedId).distanceTo(fixed) > .001 ||
        SurveyGeometry.node(f,movingId).distanceTo(destination) > .001) {
      return reject('Нельзя сохранить закреплённый конец.');
    }
    final after = GeometryService.roomFaces(f);
    final oldFaces = GeometryService.roomFaces(source);
    if (after.length != oldFaces.length || oldFaces.any((r) => !after.any((q) => q.key == r.key))) {
      return reject('Изменится состав помещений. Проверьте стык.');
    }
    for (final face in after) {
      if (!face.nodeIds.any(ids.contains)) continue;
      for (var i = 0; i < face.edges.length; i++) {
        final axis = SurveyGeometry.node(f,face.nodeIds[(i+1)%face.nodeIds.length]) -
            SurveyGeometry.node(f,face.nodeIds[i]);
        final side = face.innerPolygon[(i+1)%face.innerPolygon.length]-face.innerPolygon[i];
        if ((axis.x*side.x+axis.y*side.y) / axis.magnitude < minAxisMm) {
          return reject('Толщина стен перекрывает участок комнаты.');
        }
      }
      if (face.key == span.faceKey) {
        final side = RoomInteriorDimensionsService.forFace(face).where((d) =>
          face.nodeIds[d.startEdgeIndex] == span.a && face.nodeIds[d.endEdgeIndex] == span.b);
        if (side.length != 1 || (side.single.lengthMm-target).abs() > .001) {
          return reject('Не удаётся сохранить точный размер между углами.');
        }
        final record = SurveyLine.lines(face).where((l) =>
          l.key == 'survey/${face.key}/${([span.a,span.b]..sort()).join("/")}').firstOrNull;
        record?.record(f,target,DimensionSource.manual);
      }
    }
    final sign = shift.x.abs() > .001 ? (shift.x > 0 ? 'вправо' : 'влево') :
      (shift.y > 0 ? 'вниз' : 'вверх');
    return ResizePreview(f, '${keepA ? "Б" : "А"} $sign на ${delta.abs().toStringAsFixed(1)} мм'
      '\nСтены № ${affected.join(", ")}'
      '${movedOpenings.isEmpty ? "" : "\nСместятся: ${movedOpenings.join(", ")}"}');
  }
}

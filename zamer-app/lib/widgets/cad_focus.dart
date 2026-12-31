import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/room_interior_dimensions_service.dart';

/// The painter and tap handler use the same subset, in the same order.
class CadFocus {
  const CadFocus({this.room, this.wall, this.opening, this.object, this.dimOthers=false,this.all = false});
  final String? room, wall, opening, object;
  final bool all,dimOthers;

  bool get hasDimensions => all || room != null || (wall != null && opening == null);

  bool includes(RoomInteriorDimension d, RoomFace face, double pixelsPerMm) {
    if (all) return true;
    if (opening != null || object != null) return false;
    if (wall != null) {
      // A continuous dimension can span several wall IDs across a T junction.
      for (var i = d.startEdgeIndex; i != d.endEdgeIndex; i = (i + 1) % face.edges.length) {
        if (face.edges[i].wallId == wall) return true;
      }
      return false;
    }
    if (room != d.faceKey || d.lengthMm * pixelsPerMm < 30) return false;
    if (face.innerPolygon.length == 4 && d.startEdgeIndex >= 2 &&
        d.lengthMm * pixelsPerMm < 150) {
      final points = face.innerPolygon;
      final a = points[d.startEdgeIndex - 2], b = points[d.startEdgeIndex - 1];
      final other = b - a, v = d.end - d.start;
      if ((v.x + other.x).abs() < .05 && (v.y + other.y).abs() < .05) return false;
    }
    return true;
  }
}

/// Warm fill, pale separation line and a copper edge at constant screen width.
abstract final class CadHighlight {
  static const copper = Color(0xffc56623);
  static const cream = Color(0xfffff3dd);

  static void shape(Canvas canvas, Path path, {double unit = 1, bool error = false,
      bool room = false}) {
    final color = error ? const Color(0xffdf3348) : copper;
    canvas.drawPath(path, Paint()..color = const Color(0xffffa74c)
        .withValues(alpha: room ? .13 : .21));
    final stroke = Paint()..style = PaintingStyle.stroke..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, stroke..color = color.withValues(alpha: .19)..strokeWidth = 8 * unit);
    canvas.drawPath(path, stroke..color = cream..strokeWidth = 4 * unit);
    canvas.drawPath(path, stroke..color = color..strokeWidth = 2 * unit);
  }

  static void span(Canvas canvas, Offset a, Offset b, double unit, {double? halfWidth}) {
    final v = b - a;
    if (v.distance < .001) return;
    if (halfWidth != null) {
      final n = Offset(-v.dy, v.dx) * (math.max(3 * unit, halfWidth) / v.distance);
      shape(canvas, Path()..addPolygon([a+n, b+n, b-n, a-n], true), unit: unit);
    } else {
      final line = Paint()..strokeCap = StrokeCap.round;
      canvas.drawLine(a, b, line..color = const Color(0x55ff9b43)..strokeWidth = unit * 9);
      canvas.drawLine(a, b, line..color = cream..strokeWidth = unit * 4.5);
      canvas.drawLine(a, b, line..color = copper..strokeWidth = unit * 2.5);
    }
    for (final p in [a, b]) {
      canvas.drawCircle(p, 3.8 * unit, Paint()..color = copper);
      canvas.drawCircle(p, 2.1 * unit, Paint()..color = cream);
    }
  }

  static void furniture(Canvas canvas, Offset center, double width, double depth,
      double degrees, {double unit = 1, bool error = false}) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(degrees * math.pi / 180);
    final rect = Rect.fromCenter(center: Offset.zero, width: width, height: depth);
    shape(canvas, Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(3*unit))),
        unit: unit, error: error);
    canvas.restore();
  }
}

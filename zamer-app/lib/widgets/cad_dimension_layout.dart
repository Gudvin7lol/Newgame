import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Both the painter and the hit tester traverse faces in the same order.
class CadDimensionLayout {
  CadDimensionLayout(double zoom) : unit = 1 / math.max(.001, zoom);
  final double unit;
  final _used = <Rect>[];
  bool available(Rect box) => !_used.any(box.inflate(2*unit).overlaps);

  Rect? place(Offset a, Offset b, int millimetres) {
    final v = b-a;
    if (v.distance < 1e-8 || millimetres <= 0) return null;
    final mid = (a+b)*.5;
    final normal = Offset(-v.dy, v.dx)*(unit/v.distance);
    final along = v*(unit/v.distance);
    final width = (10+millimetres.toString().length*6.8)*unit;
    Rect? reserve(Offset center) {
      final rect = Rect.fromCenter(center: center, width: width, height: 17*unit);
      if (!available(rect)) return null;
      _used.add(rect);
      return rect;
    }
    if (v.distance >= 70*unit) {
      for (final fraction in const [0.0,-.22,.22]) {
        final box = reserve(mid+normal*11+v*fraction);
        if (box != null) return box;
      }
    }
    // Leave room for a visible witness between a tiny step and its number.
    for (final offset in const [28.0,-28.0,49.0,-49.0,70.0,-70.0]) {
      for (final shift in const [0.0, 23.0, -23.0, 46.0, -46.0]) {
        final box = reserve(mid+normal*offset+along*shift);
        if (box != null) return box;
      }
    }
    return null;
  }

  /// Reject labels crossing a concavity even when the centroid is outside.
  Rect? roomSlot(Path room, Offset center, Size size) {
    final bounds = room.getBounds();
    if (bounds.width < size.width || bounds.height < size.height) return null;
    Iterable<Offset> candidates() sync* {
      yield center;
      for (final x in const [.5,.3,.7,.15,.85]) {
        for (final y in const [.5,.3,.7,.15,.85]) {
          yield Offset(bounds.left+x*bounds.width, bounds.top+y*bounds.height);
        }
      }
    }
    for (final point in candidates()) {
      final rect = Rect.fromCenter(center:point,width:size.width,height:size.height);
      if (!available(rect) || !room.contains(point)) continue;
      if (![rect.topLeft, rect.topRight, rect.bottomLeft, rect.bottomRight].every(room.contains)) continue;
      if (Path.combine(PathOperation.difference, Path()..addRect(rect), room).computeMetrics().isNotEmpty) continue;
      _used.add(rect);
      return rect;
    }
    return null;
  }
}

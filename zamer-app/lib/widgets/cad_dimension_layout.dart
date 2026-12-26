import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Identical traversal and geometry for labels and tap targets.
/// Suppressed values reappear as more space becomes available on zoom.
class CadDimensionLayout {
  CadDimensionLayout(double zoom) : unit = 1 / math.max(.28, zoom);
  final double unit;
  final _used = <Rect>[];
  Rect? place(Offset a, Offset b, int millimetres) {
    final v=b-a;
    if(v.distance < 70*unit) return null;
    final centre=(a+b)*.5 + Offset(-v.dy,v.dx)*(11*unit/v.distance);
    final width=(10+millimetres.toString().length*6.8)*unit;
    for(final fraction in const [0.0,-.22,.22]){
      final rect=Rect.fromCenter(center:centre+v*fraction,width:width,height:17*unit);
      if(_used.any(rect.inflate(2*unit).overlaps)) continue;
      _used.add(rect);
      return rect;
    }
    return null;
  }
}

import 'dart:math' as math;

/// Local floor coordinates in millimetres. AR world coordinates must first
/// be transformed into a stable, session-local floor coordinate system.
class ScanPoint {
  final double x;
  final double z;
  const ScanPoint(this.x, this.z);
  bool get isFinite => x.isFinite && z.isFinite;
  double distanceTo(ScanPoint b) =>
      math.sqrt((x-b.x)*(x-b.x)+(z-b.z)*(z-b.z));
  Map<String, double> toJson() => {'xMm': x, 'zMm': z};
}

class ScanWall {
  final ScanPoint start;
  final ScanPoint end;
  final double heightMm;
  const ScanWall(this.start, this.end, this.heightMm);
  double get lengthMm => start.distanceTo(end);
  Map<String, Object> toJson() => {
    'start': start.toJson(), 'end': end.toJson(), 'heightMm': heightMm,
    'lengthMm': lengthMm,
  };
}

/// Validated closed room footprint; no guessed wall thickness or openings.
/// A valid geometric shape does not imply verified measurement accuracy.
class ScanRoom {
  final List<ScanPoint> corners;
  final double heightMm;
  final bool manuallyVerified;
  ScanRoom(List<ScanPoint> points, {required this.heightMm,
    this.manuallyVerified = false}) : corners = List.unmodifiable(points) {
    if (!heightMm.isFinite || heightMm <= 0 || corners.length < 3 ||
        corners.any((p) => !p.isFinite)) {
      throw ArgumentError('Invalid room coordinates or height');
    }
    for (var i = 0; i < corners.length; i++) {
      if (corners[i].distanceTo(corners[(i+1)%corners.length]) < 1) {
        throw ArgumentError('Duplicate or too-close adjacent corners');
      }
      for (var j = i+1; j < corners.length; j++) {
        if (j == i+1 || (i == 0 && j == corners.length-1)) continue;
        if (_intersects(corners[i], corners[(i+1)%corners.length],
            corners[j], corners[(j+1)%corners.length])) {
          throw ArgumentError('Self-intersecting room contour');
        }
      }
    }
    if (areaM2 < 0.000001) throw ArgumentError('Degenerate room contour');
  }

  static double _cross(ScanPoint a, ScanPoint b, ScanPoint c) =>
      (b.x-a.x)*(c.z-a.z)-(b.z-a.z)*(c.x-a.x);
  static bool _on(ScanPoint a, ScanPoint b, ScanPoint p) =>
      p.x >= math.min(a.x,b.x) && p.x <= math.max(a.x,b.x) &&
      p.z >= math.min(a.z,b.z) && p.z <= math.max(a.z,b.z);
  static bool _intersects(ScanPoint a, ScanPoint b, ScanPoint c, ScanPoint d) {
    final x = _cross(a,b,c), y = _cross(a,b,d);
    final u = _cross(c,d,a), v = _cross(c,d,b);
    return (x.sign != y.sign && u.sign != v.sign &&
            x != 0 && y != 0 && u != 0 && v != 0) ||
        (x == 0 && _on(a,b,c)) || (y == 0 && _on(a,b,d)) ||
        (u == 0 && _on(c,d,a)) || (v == 0 && _on(c,d,b));
  }

  double get areaM2 {
    var twice = 0.0;
    for (var i=0; i<corners.length; i++) {
      final a = corners[i], b = corners[(i+1)%corners.length];
      twice += a.x*b.z-b.x*a.z;
    }
    return twice.abs()/2000000;
  }
  List<ScanWall> get walls => List.unmodifiable(List.generate(corners.length,
      (i) => ScanWall(corners[i], corners[(i+1)%corners.length], heightMm)));
  double get perimeterMm => walls.fold(0.0, (sum, w) => sum+w.lengthMm);
  double get volumeM3 => areaM2 * heightMm / 1000;

  /// Uniform horizontal calibration using a manually measured wall length.
  /// Does not correct non-uniform tracking drift; does not certify accuracy.
  ScanRoom calibrateWall(int index, double referenceMm) {
    if (!referenceMm.isFinite || referenceMm <= 0) {
      throw ArgumentError('Invalid reference length');
    }
    final ratio = referenceMm / walls[index].lengthMm;
    final origin = corners[index];
    return ScanRoom(corners.map((p) => ScanPoint(
      origin.x+(p.x-origin.x)*ratio, origin.z+(p.z-origin.z)*ratio,
    )).toList(), heightMm: heightMm);
  }

  Map<String, Object> toJson() => {
    'schemaVersion': 1, 'units': 'mm',
    'corners': corners.map((p) => p.toJson()).toList(),
    'heightMm': heightMm, 'areaM2': areaM2,
    'walls': walls.map((w) => w.toJson()).toList(),
    'manuallyVerified': manuallyVerified,
  };
}

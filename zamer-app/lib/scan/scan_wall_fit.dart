import 'dart:math' as math;
import 'scan_room.dart';

class DepthSample {
  final double x, y, z;
  const DepthSample(this.x, this.y, this.z);
}

class WallCandidate {
  final ScanPoint start, end;
  final int support;
  final double verticalSpanMm;
  const WallCandidate(this.start, this.end, this.support, this.verticalSpanMm);
}

/// Experimental vertical-plane hypotheses, not a closed CAD contour.
/// Furniture and occlusions can produce false positive candidates.
List<WallCandidate> findWallCandidates(List<DepthSample> samples) {
  final remaining = samples.where((p) => p.x.isFinite && p.y.isFinite &&
    p.z.isFinite && p.y >= 250 && p.y <= 2400).take(4000).toList();
  final rng = math.Random(731);
  final walls = <WallCandidate>[];
  while (remaining.length >= 35 && walls.length < 12) {
    List<int> best = [];
    double bx = 0, bz = 0, dx = 0, dz = 0;
    for (var trial = 0; trial < 180; trial++) {
      final a = remaining[rng.nextInt(remaining.length)];
      final b = remaining[rng.nextInt(remaining.length)];
      final vx = b.x-a.x, vz = b.z-a.z;
      final length = math.sqrt(vx*vx+vz*vz);
      if (length < 600) continue;
      final ux = vx/length, uz = vz/length;
      final hits = <int>[];
      var low = double.infinity, high = -double.infinity;
      var minT = double.infinity, maxT = -double.infinity;
      for (var i = 0; i < remaining.length; i++) {
        final p = remaining[i], x = p.x-a.x, z = p.z-a.z;
        if ((x*uz-z*ux).abs() > 65) continue;
        hits.add(i);
        low = math.min(low,p.y); high = math.max(high,p.y);
        final t = x*ux+z*uz;
        minT = math.min(minT,t); maxT = math.max(maxT,t);
      }
      if (hits.length > best.length && high-low >= 1000 && maxT-minT >= 900) {
        best = hits; bx = a.x; bz = a.z; dx = ux; dz = uz;
      }
    }
    if (best.length < 35) break;
    // Refine random two-point hypothesis using the whole inlier set.
    // Robust iterations reject far residuals without forcing Manhattan geometry.
    for(var iteration=0;iteration<3;iteration++){
      var weight=0.0,mx=0.0,mz=0.0;
      for(final i in best){
        final p=remaining[i];
        final residual=((p.x-bx)*dz-(p.z-bz)*dx).abs();
        final w=1.0/math.max(1.0,residual/25.0);
        weight+=w;mx+=w*p.x;mz+=w*p.z;
      }
      if(weight<=0)break;
      mx/=weight;mz/=weight;
      var xx=0.0,xz=0.0,zz=0.0;
      for(final i in best){
        final p=remaining[i];
        final residual=((p.x-bx)*dz-(p.z-bz)*dx).abs();
        final w=1.0/math.max(1.0,residual/25.0);
        final x=p.x-mx,z=p.z-mz;
        xx+=w*x*x;xz+=w*x*z;zz+=w*z*z;
      }
      if(xx+zz<1)break;
      final angle=0.5*math.atan2(2*xz,xx-zz);
      var ux=math.cos(angle),uz=math.sin(angle);
      if(ux*dx+uz*dz<0){ux=-ux;uz=-uz;}
      if(ux*dx+uz*dz<0.985)break;
      bx=mx;bz=mz;dx=ux;dz=uz;
    }
    final offsets = <double>[], normal = <double>[];
    final heights = <double>[];
    for (final i in best) {
      final p = remaining[i], x = p.x-bx, z = p.z-bz;
      offsets.add(x*dx+z*dz);
      normal.add(x*(-dz)+z*dx);
      heights.add(p.y);
    }
    offsets.sort(); normal.sort(); heights.sort();
    final offset = normal[normal.length~/2];
    final lo = offsets[(offsets.length*0.05).floor()];
    final hi = offsets[(offsets.length*0.95).floor()];
    final span = heights[(heights.length*0.95).floor()] -
      heights[(heights.length*0.05).floor()];
    if (hi-lo >= 750 && span >= 850) {
      ScanPoint at(double t) => ScanPoint(bx+t*dx-offset*dz,bz+t*dz+offset*dx);
      walls.add(WallCandidate(at(lo),at(hi),best.length,span));
    }
    for (final i in best.reversed) { remaining.removeAt(i); }
  }
  return List.unmodifiable(walls);
}

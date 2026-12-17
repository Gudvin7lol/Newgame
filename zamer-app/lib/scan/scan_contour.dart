import 'dart:math' as math;
import 'scan_room.dart';
import 'scan_wall_fit.dart';

class ContourProposal {
  final List<ScanPoint> corners;
  final double coverage;
  const ContourProposal(this.corners, this.coverage);
}

class _Edge {
  final int id;
  final ScanPoint a, b;
  const _Edge(this.id,this.a,this.b);
  double get length => a.distanceTo(b);
}

double _cross(double ax,double az,double bx,double bz) => ax*bz-az*bx;

/// Intersect finite wall hypotheses with limited extrapolation. Never bridge
/// a missing wall or impose right angles.
ScanPoint? _join(_Edge a,_Edge b) {
  final ax=a.b.x-a.a.x, az=a.b.z-a.a.z;
  final bx=b.b.x-b.a.x, bz=b.b.z-b.a.z;
  final det=_cross(ax,az,bx,bz);
  if (det.abs() < a.length*b.length*0.20) return null;
  final dx=b.a.x-a.a.x, dz=b.a.z-a.a.z;
  final t=_cross(dx,dz,bx,bz)/det;
  final p=ScanPoint(a.a.x+t*ax,a.a.z+t*az);
  if (p.distanceTo(a.b)>450 || p.distanceTo(b.a)>450) return null;
  return p;
}

bool _containsOrigin(List<ScanPoint> polygon) {
  var inside=false;
  for (var i=0;i<polygon.length;i++) {
    final a=polygon[i], b=polygon[(i+1)%polygon.length];
    final dx=b.x-a.x,dz=b.z-a.z;
    final t=(-(a.x*dx+a.z*dz)/(dx*dx+dz*dz)).clamp(0.0,1.0);
    if (math.sqrt(math.pow(a.x+t*dx,2)+math.pow(a.z+t*dz,2))<=120) return true;
    if ((a.z>0)!=(b.z>0) && 0 < (b.x-a.x)*(-a.z)/(b.z-a.z)+a.x) inside=!inside;
  }
  return inside;
}

/// Returns null when coverage is insufficient or multiple plausible cycles
/// disagree. Origin is the user-confirmed floor anchor. No height is inferred.
ContourProposal? proposeContour(List<WallCandidate> walls) {
  final valid=walls.where((w)=>w.start.isFinite && w.end.isFinite &&
      w.start.distanceTo(w.end)>=750 && w.support>=35 &&
      w.verticalSpanMm>=850).take(12).toList();
  if (valid.length<3) return null;
  final edges=< _Edge>[
    for (var i=0;i<valid.length;i++) ...[
      _Edge(i,valid[i].start,valid[i].end),
      _Edge(i,valid[i].end,valid[i].start),
    ],
  ];
  final found=<String,ContourProposal>{};
  var visits=0;
  var exhausted=false;
  void visit(List<_Edge> path) {
    if (++visits>20000) { exhausted=true; return; }
    if (exhausted || found.length>1) return;
    if (path.length>=3) {
      final last=_join(path.last,path.first);
      if (last!=null) {
        final corners=<ScanPoint>[last];
        for (var i=0;i<path.length-1;i++) {
          corners.add(_join(path[i],path[i+1])!);
        }
        try {
          final room=ScanRoom(corners,heightMm:2700);
          var observed=0.0, total=0.0;
          var good=true;
          for (var i=0;i<path.length;i++) {
            final a=corners[i], b=corners[(i+1)%corners.length];
            final length=a.distanceTo(b);
            final ex=path[i].b.x-path[i].a.x, ez=path[i].b.z-path[i].a.z;
            if (length<500 || (b.x-a.x)*ex+(b.z-a.z)*ez<=0) {good=false;break;}
            final fraction=math.min(1.0,path[i].length/length);
            if (fraction<0.65) {good=false;break;}
            observed+=length*fraction;total+=length;
          }
          if (good && room.areaM2>=1.5 && room.areaM2<=200 &&
              observed/total>=0.78 && _containsOrigin(corners)) {
            final ids=path.map((e)=>e.id).toList()..sort();
            found[ids.join(',')]=ContourProposal(List.unmodifiable(corners),observed/total);
          }
        } on ArgumentError { /* Crossing or degenerate polygon. */ }
      }
    }
    if (path.length>=valid.length) return;
    for (final edge in edges) {
      if (edge.id<path.first.id || path.any((p)=>p.id==edge.id)) continue;
      if (_join(path.last,edge)==null) continue;
      visit([...path,edge]);
      if (exhausted || found.length>1) return;
    }
  }
  for (final edge in edges) {
    visit([edge]);
    if (exhausted || found.length>1) return null;
  }
  return found.length==1?found.values.single:null;
}

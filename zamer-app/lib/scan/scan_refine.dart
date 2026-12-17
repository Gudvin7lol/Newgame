import 'dart:math' as math;
import 'scan_room.dart';
import 'scan_wall_fit.dart';

class RefinedContour {
  final List<ScanPoint> corners;
  final double maxShiftMm;
  final int supportedWalls;
  const RefinedContour(this.corners,this.maxShiftMm,this.supportedWalls);
}
class _Line {
  final double x,z,dx,dz;
  const _Line(this.x,this.z,this.dx,this.dz);
  double residual(DepthSample p)=>((p.x-x)*dz-(p.z-z)*dx).abs();
  double along(DepthSample p)=>(p.x-x)*dx+(p.z-z)*dz;
}
double _median(List<double> a){a.sort();return a[a.length~/2];}
ScanPoint? _intersection(_Line a,_Line b){
  final det=a.dx*b.dz-a.dz*b.dx;
  if(det.abs()<0.20)return null;
  final t=((b.x-a.x)*b.dz-(b.z-a.z)*b.dx)/det;
  return ScanPoint(a.x+t*a.dx,a.z+t*a.dz);
}
/// Refines an existing contour without changing topology or imposing 90 degrees.
/// Every edge needs distributed depth evidence. Reject ambiguous large shifts.
RefinedContour? refineContour(List<ScanPoint> corners,List<DepthSample> samples){
  if(corners.length<3||corners.length>64)return null;
  try{ScanRoom(corners,heightMm:2700);}on ArgumentError{return null;}
  final points=samples.where((p)=>p.x.isFinite&&p.y.isFinite&&p.z.isFinite&&p.y>=300&&p.y<=2400).take(4000).toList();
  final raw=<_Line>[], fitted=<_Line>[];
  final evidence=<List<DepthSample>>[];
  for(var i=0;i<corners.length;i++){
    final a=corners[i],b=corners[(i+1)%corners.length],len=a.distanceTo(b);
    if(len<500)return null;
    final initial=_Line(a.x,a.z,(b.x-a.x)/len,(b.z-a.z)/len);
    raw.add(initial);
    final hits=points.where((p)=>initial.residual(p)<=110&&
      initial.along(p)>=len*0.06&&initial.along(p)<=len*0.94).toList();
    if(hits.length<30)return null;
    final bins=hits.map((p)=>(initial.along(p)/len*6).floor()).toSet();
    final ys=hits.map((p)=>p.y).toList()..sort();
    if(bins.length<4||ys[(ys.length*0.9).floor()]-ys[(ys.length*0.1).floor()]<650)return null;
    var line=initial;
    for(var iteration=0;iteration<4;iteration++){
      var sum=0.0,mx=0.0,mz=0.0;
      for(final p in hits){
        final w=1.0/math.max(1.0,line.residual(p)/25);
        sum+=w;mx+=w*p.x;mz+=w*p.z;
      }
      mx/=sum;mz/=sum;
      var xx=0.0,xz=0.0,zz=0.0;
      for(final p in hits){
        final w=1.0/math.max(1.0,line.residual(p)/25);
        final x=p.x-mx,z=p.z-mz;
        xx+=w*x*x;xz+=w*x*z;zz+=w*z*z;
      }
      final angle=0.5*math.atan2(2*xz,xx-zz);
      var dx=math.cos(angle),dz=math.sin(angle);
      if(dx*initial.dx+dz*initial.dz<0){dx=-dx;dz=-dz;}
      if(dx*initial.dx+dz*initial.dz<0.996)return null;
      line=_Line(mx,mz,dx,dz);
    }
    final before=_median(hits.map(initial.residual).toList());
    final after=_median(hits.map(line.residual).toList());
    if(after>35||after>before+2)return null;
    fitted.add(line);evidence.add(hits);
  }
  final result=<ScanPoint>[];
  var maxShift=0.0;
  for(var i=0;i<corners.length;i++){
    final p=_intersection(fitted[(i+corners.length-1)%corners.length],fitted[i]);
    if(p==null||!p.isFinite)return null;
    final shift=p.distanceTo(corners[i]);
    if(shift>120)return null;
    maxShift=math.max(maxShift,shift);result.add(p);
  }
  try{
    final before=ScanRoom(corners,heightMm:2700),after=ScanRoom(result,heightMm:2700);
    if((after.areaM2/before.areaM2-1).abs()>0.12)return null;
    for(var i=0;i<corners.length;i++){
      if((after.walls[i].lengthMm/before.walls[i].lengthMm-1).abs()>0.12)return null;
    }
  }on ArgumentError{return null;}
  var rawError=0.0,newError=0.0;
  for(var i=0;i<raw.length;i++){
    for(final p in evidence[i]){
      rawError+=math.min(110,raw[i].residual(p));
      newError+=math.min(110,fitted[i].residual(p));
    }
  }
  if(rawError<1||newError>rawError*0.85||maxShift<3)return null;
  return RefinedContour(List.unmodifiable(result),maxShift,fitted.length);
}

RefinedContour? refineFromCapture((List<ScanPoint>,List<DepthSample>) input)=>
  refineContour(input.$1,input.$2);

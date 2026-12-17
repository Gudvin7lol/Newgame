import 'dart:math' as math;
import 'scan_room.dart';
import 'scan_wall_fit.dart';

enum OpeningKind { door, window }

class OpeningObservation {
  final OpeningKind kind;
  final DepthSample a, b;
  const OpeningObservation(this.kind,this.a,this.b);
}

class ScanOpening {
  final int wallIndex;
  final OpeningKind kind;
  final double offsetMm,widthMm,bottomMm,heightMm;
  const ScanOpening(this.wallIndex,this.kind,this.offsetMm,this.widthMm,
    this.bottomMm,this.heightMm);
  double get endMm => offsetMm+widthMm;
  double get topMm => bottomMm+heightMm;
  Map<String,Object> toJson()=>{'wallIndex':wallIndex,'kind':kind.name,
    'offsetMm':offsetMm,'widthMm':widthMm,'bottomMm':bottomMm,
    'heightMm':heightMm,'source':'guidedAr','verified':false};
}

/// Both user-selected points must be near one and only one wall.
/// Missing data never creates an opening.
ScanOpening? attachOpening(ScanRoom room,OpeningObservation observation) {
  final a=observation.a,b=observation.b;
  if (![a.x,a.y,a.z,b.x,b.y,b.z].every((v)=>v.isFinite)) return null;
  final bottom=math.min(a.y,b.y), top=math.max(a.y,b.y);
  if (bottom < -80 || top > room.heightMm+80) return null;
  if (observation.kind==OpeningKind.door && bottom.abs()>120) return null;
  final base=observation.kind==OpeningKind.door?0.0:math.max(0.0,bottom);
  final h=math.min(room.heightMm,top)-base;
  if (h < (observation.kind==OpeningKind.door?1500:250)) return null;
  final matches=<ScanOpening>[];
  final walls=room.walls;
  for(var i=0;i<walls.length;i++){
    final w=walls[i], len=w.lengthMm;
    final dx=(w.end.x-w.start.x)/len,dz=(w.end.z-w.start.z)/len;
    double along(DepthSample p)=>(p.x-w.start.x)*dx+(p.z-w.start.z)*dz;
    double residual(DepthSample p)=>((p.x-w.start.x)*dz-(p.z-w.start.z)*dx).abs();
    if(residual(a)>100||residual(b)>100)continue;
    final lo=math.min(along(a),along(b)),hi=math.max(along(a),along(b));
    if(lo < -80 || hi > len+80)continue;
    final start=math.max(0.0,lo),end=math.min(len,hi);
    if(end-start < 250)continue;
    matches.add(ScanOpening(i,observation.kind,start,end-start,base,h));
  }
  return matches.length==1?matches.single:null;
}

bool openingsOverlap(ScanOpening a,ScanOpening b)=>a.wallIndex==b.wallIndex &&
  a.offsetMm<b.endMm && b.offsetMm<a.endMm &&
  a.bottomMm<b.topMm && b.bottomMm<a.topMm;

class OpeningFit {
  final List<ScanOpening> accepted;
  final int rejected;
  const OpeningFit(this.accepted,this.rejected);
}

OpeningFit fitOpenings(ScanRoom room,List<OpeningObservation> observations){
  final accepted=<ScanOpening>[];
  var rejected=0;
  for(final observation in observations){
    final opening=attachOpening(room,observation);
    if(opening==null||accepted.any((o)=>openingsOverlap(o,opening))){
      rejected++;continue;
    }
    accepted.add(opening);
  }
  return OpeningFit(List.unmodifiable(accepted),rejected);
}

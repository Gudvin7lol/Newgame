import 'dart:math' as math;
import 'dart:ui';
import '../models/models.dart';
import 'space_check_service.dart';

class WallGap {
  const WallGap(this.id,this.normal,this.mm,this.face);
  final String id;
  final Offset normal,face;
  final double mm;
}

Offset centerOf(PlanObject o)=>Offset(o.xMm,o.yMm);
double dot(Offset a,Offset b)=>a.dx*b.dx+a.dy*b.dy;
double reach(PlanObject o,Offset n){
  final a=o.rotationDeg*math.pi/180;
  final x=Offset(math.cos(a),math.sin(a));
  return (dot(x,n).abs()*o.widthMm+dot(Offset(-x.dy,x.dx),n).abs()*o.depthMm)/2;
}

List<WallGap> clearances(FloorPlan f,PlanObject o){
  final nodes={for(final n in f.nodes)n.id:Offset(n.xMm,n.yMm)};
  final nearest=<int,WallGap>{};
  for(final w in f.walls){
    if(w.demolition||w.projectLayer==ProjectLayer.demolition||
       o.elevationMm>=(w.heightOverrideMm??f.defaultHeightMm))continue;
    final a=nodes[w.startNodeId],b=nodes[w.endNodeId];
    if(a==null||b==null||(b-a).distance<.1)continue;
    final axis=(b-a)/(b-a).distance;
    final at=dot(centerOf(o)-a,axis);
    if(at<0||at>(b-a).distance)continue;
    if(w.openings.any((v)=>at>v.offsetFromStartMm&&at<v.offsetFromStartMm+v.widthMm&&
      v.sillHeightMm<=o.elevationMm&&v.heightMm+v.sillHeightMm>=o.elevationMm+o.heightMm))continue;
    var n=Offset(-axis.dy,axis.dx);
    if(dot(centerOf(o)-a,n)<0)n=-n;
    final face=a+axis*at+n*(w.thicknessMm/2);
    final gap=dot(centerOf(o)-face,n)-reach(o,n);
    if(gap<-.51)continue;
    final key=(n.direction*2/math.pi).round()%4;
    if(gap<(nearest[key]?.mm??double.infinity)){
      nearest[key]=WallGap(w.id,n,math.max(0.0,gap),face);
    }
  }
  return nearest.values.toList()..sort((a,b)=>a.mm.compareTo(b.mm));
}

List<PlanObject> members(FloorPlan f,PlanObject o)=>o.bundle.isEmpty?[o]:
  f.planObjects.where((v)=>v.bundle==o.bundle).toList();

/// Commit rigid transformations together, rolling back all members on a collision.
bool transformSet(FloorPlan f,List<PlanObject> items,Offset Function(PlanObject) to,
    {double degrees=0}){
  if(items.any((o)=>o.pinned))return false;
  final old={for(final o in items)o:(centerOf(o),o.rotationDeg)};
  final next={for(final o in items)o:to(o)};
  for(final o in items){
    final p=next[o]!;
    o..xMm=p.dx..yMm=p.dy..rotationDeg=(o.rotationDeg+degrees)%360;
    if(!p.dx.isFinite||!p.dy.isFinite||SpaceCheckService.intersectsWall(f,o)){
      for(final v in items){
        final (pos,angle)=old[v]!;
        v..xMm=pos.dx..yMm=pos.dy..rotationDeg=angle;
      }
      return false;
    }
  }
  return true;
}

bool turnSet(FloorPlan f,PlanObject anchor,double degrees){
  final origin=centerOf(anchor),a=degrees*math.pi/180;
  return transformSet(f,members(f,anchor),(o){
    final p=centerOf(o)-origin;
    return origin+Offset(p.dx*math.cos(a)-p.dy*math.sin(a),p.dx*math.sin(a)+p.dy*math.cos(a));
  },degrees:degrees);
}
bool setGap(FloorPlan f,PlanObject o,WallGap g,double mm){
  if(!mm.isFinite||mm<0)return false;
  final shift=g.normal*(mm-g.mm);
  final selection=members(f,o);
  final saved={for(final v in selection)v:centerOf(v)};
  if(selection.any((v)=>v.pinned))return false;
  // Do not jump across the opposite wall when a value was mistyped.
  // Limit travel by the project extent before subdividing a long edit.
  var span=0.0;
  for(final v in f.nodes){
    span=math.max(span,(Offset(v.xMm,v.yMm)-centerOf(o)).distance);
  }
  if(mm>span+1)return false;
  final parts=(shift.distance/50).ceil().clamp(1,4096);
  for(var i=1;i<=parts;i++){
    if(!transformSet(f,selection,(v)=>saved[v]!+shift*(i/parts))){
      for(final v in selection){v..xMm=saved[v]!.dx..yMm=saved[v]!.dy;}
      return false;
    }
  }
  return true;
}

Offset magnet(FloorPlan f,PlanObject o,double radius){
  final pos=centerOf(o);
  double correction(Offset axis){
    final edge=reach(o,axis);
    var best=radius;
    for(final v in f.planObjects){
      if(o==v||v.layer==ProjectLayer.demolition||(o.bundle.isNotEmpty&&v.bundle==o.bundle))continue;
      final d=centerOf(v)-pos;
      if(d.distance>math.max(o.widthMm,o.depthMm)+math.max(v.widthMm,v.depthMm)+750)continue;
      final along=dot(d,axis),other=reach(v,axis);
      for(final dx in [along,along+other-edge,along-other+edge,along+other+edge,along-other-edge]){
        if(dx.abs()<best.abs())best=dx;
      }
    }
    return best==radius?0:best;
  }
  var shift=Offset(correction(const Offset(1,0)),correction(const Offset(0,1)));
  for(final g in clearances(f,o)){
    if(g.mm>radius)break;
    shift-=g.normal*(dot(shift,g.normal)+g.mm);
  }
  return shift;
}


/// The corner opposite the finger stays fixed in world coordinates, even
/// when the cabinet is rotated. All intermediate steps use the same seed.
bool resizeCorner(FloorPlan floor,PlanObject live,PlanObject start,Offset sign,Offset travel){
  if(live.pinned||live.bundle.isNotEmpty||!travel.isFinite)return false;
  final a=start.rotationDeg*math.pi/180;
  final x=Offset(math.cos(a),math.sin(a)),y=Offset(-x.dy,x.dx);
  final w=math.max(1.0,(start.widthMm+sign.dx*dot(travel,x)).roundToDouble());
  final d=math.max(1.0,(start.depthMm+sign.dy*dot(travel,y)).roundToDouble());
  final center=centerOf(start)+x*((w-start.widthMm)*sign.dx/2)+y*((d-start.depthMm)*sign.dy/2);
  final next=PlanObject.fromJson(start.toJson())..widthMm=w..depthMm=d..xMm=center.dx..yMm=center.dy;
  if(SpaceCheckService.intersectsWall(floor,next))return false;
  live..widthMm=w..depthMm=d..xMm=center.dx..yMm=center.dy;
  return true;
}

List<PlanObject> copySet(FloorPlan floor,List<PlanObject> originals,String serial){
  if(originals.isEmpty)return [];
  Rect? bounds;
  for(final v in originals){
    final r=Rect.fromCenter(center:centerOf(v),width:2*reach(v,const Offset(1,0)),height:2*reach(v,const Offset(0,1)));
    bounds=bounds?.expandToInclude(r)??r;
  }
  final dx=bounds!.width+40,dy=bounds.height+40;
  final clones=[for(final (i,v) in originals.indexed)PlanObject.fromJson({...v.toJson(),
    'id':'$serial-$i','bundle':originals.length==1?'':'group-$serial','pinned':false})];
  for(final shift in [Offset(dx,0),Offset(-dx,0),Offset(0,dy),Offset(0,-dy),const Offset(180,180),const Offset(-180,-180)]){
    for(final (i,v) in clones.indexed){
      v..xMm=originals[i].xMm+shift.dx..yMm=originals[i].yMm+shift.dy;
    }
    if(!clones.any((v)=>SpaceCheckService.intersectsWall(floor,v)))return clones;
  }
  return [];
}

List<PlanObject> cabinetRun(PlanObject anchor,List<PlanObject> modules,bool left,String group){
  final x=Offset.fromDirection(anchor.rotationDeg*math.pi/180),y=Offset(-x.dy,x.dx);
  var offset=anchor.widthMm/2;
  final result=<PlanObject>[];
  for(final (i,part) in modules.indexed){
    final center=centerOf(anchor)+x*((left?-1:1)*(offset+part.widthMm/2))+y*((part.depthMm-anchor.depthMm)/2);
    result.add(PlanObject.fromJson({...part.toJson(),'id':'$group-$i','bundle':group})
      ..xMm=center.dx..yMm=center.dy..rotationDeg=anchor.rotationDeg..elevationMm=anchor.elevationMm
      ..finish=anchor.finish..baseFinish=anchor.baseFinish..topFinish=anchor.topFinish);
    offset+=part.widthMm;
  }
  return result;
}

/// One logical pixel per millimetre, independent of plan zoom.
/// Suppress small lateral finger tremors on near-horizontal/vertical strokes.
Offset fineShift(Offset travel){
  final x=travel.dx.roundToDouble(),y=travel.dy.roundToDouble();
  final dead=math.min(6.0,math.max(x.abs(),y.abs())*.12);
  return Offset(x.abs()<=dead?0:x,y.abs()<=dead?0:y);
}

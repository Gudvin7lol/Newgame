import 'dart:math' as math;
import '../models/models.dart';
import 'room_interior_dimensions_service.dart';
import 'survey_geometry.dart';

/// A bare number always uses the selected unit, never a magnitude heuristic.
double? readingMm(String raw,{bool metres=false}) {
  final m=RegExp(r'^([0-9]+(?:[.,][0-9]+)?)\s*(mm|см|cm|мм|м|m)?$')
      .firstMatch(raw.trim().toLowerCase());
  if(m==null)return null;
  final factor=switch(m[2]){
    'mm'||'мм'=>1, 'cm'||'см'=>10, 'm'||'м'=>1000, _=>metres?1000:1,
  };
  final n=double.parse(m[1]!.replaceAll(',','.'))*factor;
  if(!n.isFinite||n<1||n>100000)return null;
  return (n*1000).round()/1000;
}

List<double> interiorDegrees(List<Vertex> points){
  final n=points.length;
  final winding=List.generate(n,(i)=>SurveyGeometry.cross(points[i],points[(i+1)%n]))
    .fold<double>(0,(a,b)=>a+b).sign;
  if(n<3||winding==0)throw StateError('Контур вырожден');
  return List.generate(n,(i){
    final a=points[i]-points[(i+n-1)%n],b=points[(i+1)%n]-points[i];
    if(a.magnitude<.001||b.magnitude<.001)throw StateError('Совпали углы');
    return 180.0-math.atan2(winding*SurveyGeometry.cross(a,b),a.x*b.x+a.y*b.y)*180/math.pi;
  });
}

/// Distances from a fixed laser plane. Smaller readings mark the limiting
/// point on both surfaces. Never infer the ceiling from the floor or vice versa.
class LevelMap {
  LevelMap(this.floor,this.face) {
    final corners=RoomInteriorDimensionsService.forFace(face);
    for(final c in corners){
      points.add(c.start);
      ids.add(face.nodeIds[c.startEdgeIndex]);
    }
    if(points.length<3)return;
    final mid=points.reduce((a,b)=>a+b)*(1.0/points.length);
    if(inside(mid)&&points.every((p)=>p.distanceTo(mid)>1)){
      ids.add('@center');
      points.add(mid);
    }
  }
  final FloorPlan floor;
  final RoomFace face;
  final points=<Vertex>[];
  final ids=<String>[];
  int get corners=>ids.length-(ids.lastOrNull=='@center'?1:0);
  String label(int i)=>i==corners?'Центр':'Угол ${i+1}';
  String key(int i,bool up)=>'level/v1/${Uri.encodeComponent(face.key)}/${up?"up":"down"}/${Uri.encodeComponent(ids[i])}';
  double? read(int i,bool up)=>floor.dimensionRecords[key(i,up)]?.valueMm;
  double? height(int i){
    final a=read(i,false),b=read(i,true);
    return a==null||b==null?null:a+b;
  }
  void put(int i,bool up,double mm,DimensionSource source){
    if(!mm.isFinite||mm<1||mm>100000)throw ArgumentError.value(mm);
    final k=key(i,up), old=floor.dimensionRecords[k];
    if(old?.valueMm==mm&&old?.source==source)return;
    if(old==null){
      floor.dimensionRecords[k]=DimensionRecord(valueMm:mm,source:source,
        recordedAt:DateTime.now(),author:'Лазерный уровень');
    }else{
      old.revise(mm,source,'Лазерный уровень');
    }
  }
  bool inside(Vertex p){
    var odd=false;
    for(int i=0,j=corners-1;i<corners;j=i++){
      final a=points[i],b=points[j];
      if((a.y>p.y)!=(b.y>p.y)&&p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x)odd=!odd;
    }
    return odd;
  }
  List<double> samples(bool up)=>[for(int i=0;i<points.length;i++) if(read(i,up)!=null)read(i,up)!];
  // Area integration on a regular grid clipped to the actual room. Interior
  // heights are estimates, not observed values. All vertices are required.
  LevelResult? estimate(bool up,double base){
    if(!base.isFinite||base<0||base>10000||corners<3)return null;
    final pairs=<(Vertex,double)>[];
    for(int i=0;i<points.length;i++){
      final v=read(i,up);
      if(v==null&&i<corners)return null;
      if(v!=null){
        if(!v.isFinite||v<=0)return null;
        pairs.add((points[i],v));
      }
    }
    final min=pairs.map((e)=>e.$2).reduce(math.min);
    final max=pairs.map((e)=>e.$2).reduce(math.max);
    final xs=points.map((e)=>e.x),ys=points.map((e)=>e.y);
    final x0=xs.reduce(math.min),y0=ys.reduce(math.min);
    final dx=(xs.reduce(math.max)-x0)/48,dy=(ys.reduce(math.max)-y0)/48;
    var total=0.0, count=0;
    for(int y=0;y<48;y++)for(int x=0;x<48;x++){
      final p=Vertex(x0+(x+.5)*dx,y0+(y+.5)*dy);
      if(!inside(p))continue;
      double weights=0, sum=0;
      for(final (pt,value) in pairs){
        final w=1.0/math.max(1e-8,pt.squaredDistanceTo(p));
        weights+=w;
        sum+=(value-min)*w;
      }
      total+=sum/weights;
      count++;
    }
    if(count==0)return null;
    final average=base+total/count;
    return LevelResult(max-min,average,average*face.areaM2/1000);
  }
}
class LevelResult{
  const LevelResult(this.spread,this.mean,this.volume);
  final double spread,mean,volume;
}

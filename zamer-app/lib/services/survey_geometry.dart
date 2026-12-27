import 'dart:math' as math;
import '../models/models.dart';
import 'wall_limits.dart';
import 'geometry_service.dart';
import 'room_interior_dimensions_service.dart';

class SurveyLine {
  SurveyLine(this.key,this.name,this.mm,this.i,this.j);
  final String key,name;
  final int i,j;
  final double mm;

  static List<SurveyLine> lines(RoomFace face){
    final corners=RoomInteriorDimensionsService.forFace(face).toList();
    SurveyLine line(int i,int j,bool diagonal){
      final a=corners[i],b=corners[j];
      final ids=[face.nodeIds[a.startEdgeIndex],face.nodeIds[b.startEdgeIndex]]..sort();
      return SurveyLine('survey/${face.key}/${ids.join("/")}',
        '${diagonal?"Диагональ":"Стена"} ${i+1}–${j+1}',a.start.distanceTo(b.start),i,j);
    }
    final n=corners.length;
    return [
      if(n>=3)for(int i=0;i<n;i++)line(i,(i+1)%n,false),
      for(int i=2;i<n-1;i++)line(0,i,true),
      if(n==4)line(1,3,true),
    ];
  }
  void record(FloorPlan floor,double value,DimensionSource source){
    if(!value.isFinite || value<=0)throw ArgumentError.value(value);
    final old=floor.dimensionRecords[key];
    if(old!=null){old.revise(value,source,'Обмер');return;}
    floor.dimensionRecords[key]=DimensionRecord(valueMm:value,source:source,author:'Обмер',recordedAt:DateTime.now());
  }
}

typedef Vertex=math.Point<double>;

class SurveyGeometry {
  static double cross(Vertex a,Vertex b)=>a.x*b.y-a.y*b.x;
  static Vertex node(FloorPlan f,String id){
    final n=f.nodeById(id)!;
    return Vertex(n.xMm,n.yMm);
  }
  static String? lockConflict(FloorPlan previous,FloorPlan next){
    for(final w in previous.walls){
      if(!w.lockLength&&!w.lockDirection)continue;
      final v=next.wallById(w.id);
      if(v==null)return 'Сначала снимите фиксацию стены';
      final a=node(previous,w.endNodeId)-node(previous,w.startNodeId);
      final b=node(next,v.endNodeId)-node(next,v.startNodeId);
      if(w.lockLength&&(a.magnitude-b.magnitude).abs()>.1)return 'Длина стены зафиксирована';
      if(w.lockDirection&&(cross(a,b).abs()>.00001*a.magnitude*b.magnitude||a.x*b.x+a.y*b.y<=0))return 'Направление стены зафиксировано';
    }
    return null;
  }

  /// Triangulate in finished-face coordinates, then intersect the offset
  /// wall centre lines. Keep the first corner and bearing as the datum.
  static FloorPlan preview(FloorPlan original,RoomFace face){
    final f=FloorPlan.fromJson(original.toJson());
    final old=face.innerPolygon,n=old.length;
    final lines=SurveyLine.lines(face);
    if(n<3||lines.length<n||face.edges.length!=n||
        face.edges.any((e)=>f.wallById(e.wallId)!.isCurved)||
        List.generate(n,(i)=>i).any((i)=>cross(old[(i+1)%n]-old[i],old[(i+2)%n]-old[(i+1)%n])<=1)){
      throw StateError('Для пересчёта нужен выпуклый контур без промежуточных узлов');
    }
    final ids=face.edges.map((e)=>e.wallId).toSet();
    if(f.walls.any((w)=>!ids.contains(w.id)&&(face.nodeIds.contains(w.startNodeId)||face.nodeIds.contains(w.endNodeId)))||
        f.electricalPoints.any((p)=>ids.contains(p.wallId))){
      throw StateError('Есть общие узлы или электрика. Измените стены по отдельности');
    }
    double getLength(int i,int j){
      final l=lines.firstWhere((v)=>v.i==i&&v.j==j||v.i==j&&v.j==i);
      final m=f.dimensionRecords[l.key]?.valueMm;
      if(m==null||!m.isFinite||m<minWallMm||m>100000)throw StateError('Укажите размер от 1 мм до 100 м · ${l.name}');
      return m;
    }
    final p=<Vertex>[old.first,old.first+(old[1]-old[0])*(getLength(0,1)/old[0].distanceTo(old[1]))];
    for(int i=2;i<n;i++){
      final a=p.last-p.first,d=a.magnitude,b=getLength(0,i),c=getLength(i-1,i);
      final x=(b*b+d*d-c*c)/(2*d),h=b*b-x*x;
      if(h<=1)throw StateError('Стороны и диагональ не образуют треугольник у угла ${i+1}');
      p.add(p.first+a*(x/d)+Vertex(-a.y,a.x)*(math.sqrt(h)/d));
    }
    for(final l in lines){
      final m=f.dimensionRecords[l.key];
      if(m!=null&&(p[l.i].distanceTo(p[l.j])-m.valueMm).abs()>=5)throw StateError('Противоречие · ${l.name}. Проверьте диагонали');
    }
    final axes=<Vertex>[],directions=<Vertex>[];
    for(int i=0;i<n;i++){
      final v=p[(i+1)%n]-p[i];
      if(p.asMap().entries.any((e)=>e.key!=i&&e.key!=(i+1)%n&&cross(v,e.value-p[i])<=1))throw StateError('Контур пересекается или меняет форму');
      final w=f.wallById(face.edges[i].wallId)!;
      axes.add(p[i]+Vertex(v.y,-v.x)*(w.thicknessMm/(2*v.magnitude)));
      directions.add(v);
    }
    for(int i=0;i<n;i++){
      final j=(i+n-1)%n,u=directions[j],v=directions[i];
      final pos=axes[j]+u*(cross(axes[i]-axes[j],v)/cross(u,v));
      f.nodeById(face.edges[i].fromNodeId)!..xMm=pos.x..yMm=pos.y;
    }
    final reason=lockConflict(original,f);
    if(reason!=null)throw StateError(reason);
    for(final w in f.walls.where((w)=>ids.contains(w.id))){
      if(w.openings.any((o)=>o.offsetFromStartMm+o.widthMm>f.wallLengthMm(w)))throw StateError('Проём выйдет за край стены');
    }
    final faces=GeometryService.roomFaces(f);
    if(faces.length!=GeometryService.roomFaces(original).length)throw StateError('Изменится соседний контур');
    final updated=faces.firstWhere((v)=>v.key==face.key,orElse:()=>throw StateError('Изменится состав стен'));
    for(final edge in face.edges){
      for(final w in f.walls.where((w)=>!ids.contains(w.id))){
        final a=node(f,edge.fromNodeId),b=node(f,edge.toNodeId),c=node(f,w.startNodeId),d=node(f,w.endNodeId);
        if(cross(b-a,c-a)*cross(b-a,d-a)<=0&&cross(d-c,a-c)*cross(d-c,b-c)<=0&&
          math.max(math.min(a.x,b.x),math.min(c.x,d.x))<=math.min(math.max(a.x,b.x),math.max(c.x,d.x))&&
          math.max(math.min(a.y,b.y),math.min(c.y,d.y))<=math.min(math.max(a.y,b.y),math.max(c.y,d.y)))throw StateError('Пересечение с другой стеной');
      }
    }
    if(SurveyLine.lines(updated).any((l)=>f.dimensionRecords.containsKey(l.key)&&(f.dimensionRecords[l.key]!.valueMm-l.mm).abs()>=5))throw StateError('Не удалось согласовать размеры');
    return f;
  }
}

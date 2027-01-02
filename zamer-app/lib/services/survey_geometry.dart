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
    if(n<3 || face.edges.length!=n ||
        RoomInteriorDimensionsService.forFace(face).length!=n ||
        face.edges.any((e)=>f.wallById(e.wallId)!.isCurved)){
      throw StateError('Для пересчёта нужны прямые стены без промежуточных узлов');
    }
    final ids=face.edges.map((e)=>e.wallId).toSet();
    final external = f.walls.where((w)=>!ids.contains(w.id)).toList();
    final shared = {for(final w in external) ...[w.startNodeId,w.endNodeId]}
        .intersection(face.nodeIds.toSet());
    bool intersects(Vertex a,Vertex b,Vertex c,Vertex d) {
      bool overlap(double a,double b,double c,double d) =>
        math.max(math.min(a,b),math.min(c,d)) <= math.min(math.max(a,b),math.max(c,d)) + 1e-6;
      return overlap(a.x,b.x,c.x,d.x) && overlap(a.y,b.y,c.y,d.y) &&
        cross(b-a,c-a)*cross(b-a,d-a)<=0 && cross(d-c,a-c)*cross(d-c,b-c)<=0;
    }
    void simple(List<Vertex> points){
      for(int i=0;i<n;i++){
        for(int j=i+2;j<n;j++){
          if(i==0 && j==n-1) continue;
          if(intersects(points[i],points[(i+1)%n],points[j],points[(j+1)%n])){
            throw StateError('Пересечение сторон ${i+1} и ${j+1}');
          }
        }
      }
    }
    double getLength(int i,int j){
      final l=lines.firstWhere((v)=>v.i==i&&v.j==j||v.i==j&&v.j==i);
      final m=f.dimensionRecords[l.key]?.valueMm;
      if(m==null||!m.isFinite||m<minWallMm||m>100000)throw StateError('Укажите размер от 1 мм до 100 м · ${l.name}');
      return m;
    }
    // Rotate the triangle fan when only the other diagonal was accessible.
    final shift=n==4&&!f.dimensionRecords.containsKey(lines[4].key)&&f.dimensionRecords.containsKey(lines[5].key)?1:0;
    int corner(int i)=>(i+shift)%n;
    final p=<Vertex>[old[shift],old[shift]+(old[corner(1)]-old[shift])*(getLength(shift,corner(1))/old[shift].distanceTo(old[corner(1)]))];
    for(int i=2;i<n;i++){
      final a=p.last-p.first,d=a.magnitude,b=getLength(shift,corner(i)),c=getLength(corner(i-1),corner(i));
      final x=(b*b+d*d-c*c)/(2*d),h=b*b-x*x;
      if(h<=1)throw StateError('Стороны и диагональ не образуют треугольник у угла ${corner(i)+1}');
      // Each triangle has two solutions. Preserve the measured side
      // of the diagonal, including reflex corners of a recessed room.
      final orientation=cross(old[corner(i-1)]-old[shift],old[corner(i)]-old[shift]);
      if(orientation.abs()<=1 || d<=0 || !h.isFinite){
        throw StateError('Неоднозначная диагональ у угла ${corner(i)+1}');
      }
      p.add(p.first+a*(x/d)+Vertex(-a.y,a.x)*(orientation.sign*math.sqrt(h)/d));
    }
    if(shift!=0){
      p.insert(0,p.removeLast());
      final first=p.first,v=p[1]-p.first,axis=old[1]-old.first;
      final turn=math.atan2(axis.y,axis.x)-math.atan2(v.y,v.x);
      for(int i=0;i<n;i++){
        final a=p[i]-first;
        p[i]=old.first+Vertex(a.x*math.cos(turn)-a.y*math.sin(turn),a.x*math.sin(turn)+a.y*math.cos(turn));
      }
    }
    for(final l in lines){
      final m=f.dimensionRecords[l.key];
      if(m!=null&&(p[l.i].distanceTo(p[l.j])-m.valueMm).abs()>=5)throw StateError('Противоречие · ${l.name}. Расхождение ${(p[l.i].distanceTo(p[l.j])-m.valueMm).abs().toStringAsFixed(1)} мм. Проверьте диагонали');
    }
    simple(p);
    final axes=<Vertex>[],directions=<Vertex>[];
    for(int i=0;i<n;i++){
      final v=p[(i+1)%n]-p[i];
      final turn=cross(v,p[(i+2)%n]-p[(i+1)%n]);
      final originalTurn=cross(old[(i+1)%n]-old[i],old[(i+2)%n]-old[(i+1)%n]);
      if(!turn.isFinite || turn.abs()<=1 || originalTurn*turn<=0) {
        throw StateError('Изменится направление угла ${(i+1)%n+1}');
      }
      final w=f.wallById(face.edges[i].wallId)!;
      axes.add(p[i]+Vertex(v.y,-v.x)*(w.thicknessMm/(2*v.magnitude)));
      directions.add(v);
    }
    for(int i=0;i<n;i++){
      final j=(i+n-1)%n,u=directions[j],v=directions[i];
      final pos=axes[j]+u*(cross(axes[i]-axes[j],v)/cross(u,v));
      f.nodeById(face.edges[i].fromNodeId)!..xMm=pos.x..yMm=pos.y;
    }
    simple([for(final e in face.edges) node(f,e.fromNodeId)]);
    for(final id in shared){
      if(node(f,id).distanceTo(node(original,id))>.001){
        throw StateError('Пересчёт сдвинет общую стену. Измените соседние комнаты вместе');
      }
    }
    for(final point in f.electricalPoints.where((p)=>ids.contains(p.wallId))){
      final w=f.wallById(point.wallId!)!;
      final start=node(original,w.startNodeId), end=node(original,w.endNodeId);
      final a=node(f,w.startNodeId), b=node(f,w.endNodeId);
      if(a.distanceTo(start)<.001 && b.distanceTo(end)<.001) continue;
      if(f.electricalNetwork?.cables.any((c)=>c.fromPointId==point.id||c.toPointId==point.id)==true){
        throw StateError('Перенос точки изменит трассу. Проверьте электрику');
      }
      final u=(end-start)*(1.0/end.distanceTo(start));
      final v=(b-a)*(1.0/b.distanceTo(a));
      final delta=Vertex(point.xMm,point.yMm)-start;
      final offset=point.wallOffsetMm ?? (u.x*delta.x+u.y*delta.y);
      if(!offset.isFinite || offset<0 || offset>b.distanceTo(a) ||
        w.openings.any((o)=>offset>o.offsetFromStartMm && offset<o.offsetFromStartMm+o.widthMm)){
        throw StateError('Электроточка выйдет за стену или попадёт в проём');
      }
      final moved=a+v*offset+Vertex(-v.y,v.x)*cross(u,delta);
      point..xMm=moved.x..yMm=moved.y..wallOffsetMm=offset;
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
        final common = {edge.fromNodeId,edge.toNodeId}.intersection({w.startNodeId,w.endNodeId});
        if(common.isNotEmpty){
          final origin=node(f,common.first);
          final u=(a.distanceTo(origin)<.001?b:a)-origin;
          final v=(c.distanceTo(origin)<.001?d:c)-origin;
          if(common.length>1 || (cross(u,v).abs()<.001 && u.x*v.x+u.y*v.y>0)){
            throw StateError('Наложение стен');
          }
        }else if(intersects(a,b,c,d)){
          throw StateError('Пересечение с другой стеной');
        }
      }
    }
    if(SurveyLine.lines(updated).any((l)=>f.dimensionRecords.containsKey(l.key)&&(f.dimensionRecords[l.key]!.valueMm-l.mm).abs()>=5))throw StateError('Не удалось согласовать размеры');
    return f;
  }
}

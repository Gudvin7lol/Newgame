import '../models/models.dart';
import 'geometry_service.dart';
import 'survey_geometry.dart';

class PlanBatch {
  static FloorPlan preview(FloorPlan original,Set<String> selected,double dx,double dy,double offset,bool copy){
    if(selected.isEmpty||[dx,dy,offset].any((n)=>!n.isFinite||n.abs()>100000))throw StateError('Проверьте выбор и смещение');
    final f=FloorPlan.fromJson(original.toJson());
    final prefix='batch-${DateTime.now().microsecondsSinceEpoch}-';
    final nodes=<String>{};
    final changed=<String>{};
    for(final w in f.walls){
      if(selected.contains('w/${w.id}')){
        if(copy)throw StateError('Копирование доступно для предметов. Стены можно сдвигать.');
        nodes.addAll([w.startNodeId,w.endNodeId]);
      }
    }
    for(final n in f.nodes.where((n)=>nodes.contains(n.id))){n.xMm+=dx;n.yMm+=dy;}
    for(final w in f.walls){
      final moved=nodes.contains(w.startNodeId)||nodes.contains(w.endNodeId);
      if(moved){
        changed.add(w.id);
        if(w.isCurved||f.electricalPoints.any((p)=>p.wallId==w.id))throw StateError('Затронута дуга или стена с электрикой');
      }
      var touched=false;
      for(final o in w.openings){
        if(!selected.contains('o/${o.id}'))continue;
        if(copy)throw StateError('Копировать можно только предметы');
        o.offsetFromStartMm+=offset;touched=true;
      }
      if(!moved&&!touched)continue;
      final len=f.wallLengthMm(w);
      if(len<120||len>100000)throw StateError('Недопустимая длина стены');
      double min=0;
      for(final o in w.openings.toList()..sort((a,b)=>a.offsetFromStartMm.compareTo(b.offsetFromStartMm))){
        if(o.offsetFromStartMm<min||o.offsetFromStartMm+o.widthMm>len)throw StateError('Конфликт проёмов');
        min=o.offsetFromStartMm+o.widthMm;
      }
    }
    for(final o in f.planObjects.toList()){
      if(!selected.contains('p/${o.id}'))continue;
      final v=copy?PlanObject.fromJson({...o.toJson(),'id':prefix+o.id}):o;
      if(copy)f.planObjects.add(v);
      v.xMm+=dx;v.yMm+=dy;
    }
    final reason=SurveyGeometry.lockConflict(original,f);
    if(reason!=null)throw StateError(reason);
    if(changed.isNotEmpty){
      for(final w in f.walls.where((w)=>changed.contains(w.id))){
        final a=SurveyGeometry.node(f,w.startNodeId),b=SurveyGeometry.node(f,w.endNodeId);
        for(final v in f.walls){
          if(w==v)continue;
          final c=SurveyGeometry.node(f,v.startNodeId),d=SurveyGeometry.node(f,v.endNodeId);
          final u=b-a,z=d-c;
          final den=SurveyGeometry.cross(u,z);
          if(den.abs()<.001){
            if(SurveyGeometry.cross(c-a,u).abs()>.01)continue;
            double station(Vertex p)=>((p.x-a.x)*u.x+(p.y-a.y)*u.y)/(u.x*u.x+u.y*u.y);
            final t=station(c),s=station(d);
            if(t<=0&&s<=0||t>=1&&s>=1)continue;
            throw StateError('Стены накладываются');
          }
          final t=SurveyGeometry.cross(c-a,z)/den,s=SurveyGeometry.cross(c-a,u)/den;
          if(t>=0&&t<=1&&s>=0&&s<=1&&(t>0&&t<1||s>0&&s<1))throw StateError('Появится пересечение стен');
        }
      }
      if(GeometryService.roomFaces(f).length!=GeometryService.roomFaces(original).length)throw StateError('Изменится число помещений');
    }
    return f;
  }
}

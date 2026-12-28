import 'dart:math' as math;
import '../models/models.dart';
import 'wall_limits.dart';
import 'geometry_service.dart';
import 'measure_resize.dart';

enum PlanEdit { room, parallel, divide, centre }

/// Build on a detached floor. All segments succeed together or nothing changes.
class PrecisionPlan {
  static FloorPlan preview(FloorPlan original,PlanEdit edit,List<double> values,
      {String? wallId,int reference=1, ProjectLayer layer=ProjectLayer.existing}){
    if(values.isEmpty||values.any((n)=>!n.isFinite||n.abs()>1000000))throw StateError('Проверьте значения.');
    final f=FloorPlan.fromJson(original.toJson());
    final wall=wallId==null?null:f.wallById(wallId);
    final points=<math.Point<double>>[];
    double thickness=wall?.thicknessMm??100;
    if(edit==PlanEdit.room){
      final x=values[0],y=values[1],angle=values[5]*math.pi/180;
      thickness=values[4];
      final w=values[2]+reference*thickness,h=values[3]+reference*thickness;
      if(thickness<30||thickness>1500||math.min(w,h)-thickness<minAxisMm||math.max(w,h)>100000){
        throw StateError('Проверьте габариты и толщину стены (30–1500 мм).');
      }
      for(final p in [(0.0,0.0),(w,0.0),(w,h),(0.0,h),(0.0,0.0)]){
        points.add(math.Point(x+p.$1*math.cos(angle)-p.$2*math.sin(angle),
          y+p.$1*math.sin(angle)+p.$2*math.cos(angle)));
      }
    }else{
      if(wall==null||wall.isCurved)throw StateError('Выберите прямую стену.');
      final len=f.wallLengthMm(wall);
      if(edit==PlanEdit.divide){
        GeometryService.divideWall(f,wall,values.first);
        return f;
      }
      if(edit==PlanEdit.centre){
        final target=values.first;
        if(target<minWallMm||target>100000||len<minAxisMm){
          throw StateError('Укажите длину от 1 мм до 100 м');
        }
        if((target-len).abs()<.001)return f;
        final a=f.nodeById(wall.startNodeId)!,b=f.nodeById(wall.endNodeId)!;
        final shiftX=(b.xMm-a.xMm)*(target-len)/(2*len);
        final shiftY=(b.yMm-a.yMm)*(target-len)/(2*len);
        // Same connected-run solver as the main dimension editor. Execute
        // both halves on detached copies: failure on either side cannot
        // leave a changed wall or opening in the source.
        final first=ResizePreview.build(f,
            MeasureSpan(a.id,b.id,len,null,'По оси участка'),
            (len+target)/2,true);
        if(!first.valid)throw StateError('От центра, сторона Б: ${first.message}');
        final halfway=first.floor!;
        final second=ResizePreview.build(halfway,
            MeasureSpan(a.id,b.id,halfway.wallLengthMm(halfway.wallById(wall.id)!),
                null,'По оси участка'),target,false);
        if(!second.valid)throw StateError('От центра, сторона А: ${second.message}');
        final result=second.floor!;
        final newA=result.nodeById(a.id)!,newB=result.nodeById(b.id)!;
        // Exact endpoint positions imply an unchanged centre and bearing.
        // Never allow a shared constraint to shift one side a second time.
        if((newA.xMm-(a.xMm-shiftX)).abs()>.001||
            (newA.yMm-(a.yMm-shiftY)).abs()>.001||
            (newB.xMm-(b.xMm+shiftX)).abs()>.001||
            (newB.yMm-(b.yMm+shiftY)).abs()>.001||
            (result.wallLengthMm(result.wallById(wall.id)!)-target).abs()>.001){
          throw StateError('Общие примыкания не позволяют сохранить центр.');
        }
        return result;
      }
      final a=f.nodeById(wall.startNodeId)!,b=f.nodeById(wall.endNodeId)!;
      if(values.first.abs()<thickness||len<minAxisMm)throw StateError('Недостаточный отступ между стенами.');
      final k=values.first/len;
      for(final n in [a,b]){
        points.add(math.Point(n.xMm-(b.yMm-a.yMm)*k,n.yMm+(b.xMm-a.xMm)*k));
      }
    }
    var start=GeometryService.ensureAnchor(f,points.first,captureMm:.5,newNodeRoundingMm:0);
    for(final p in points.skip(1)){
      final drawn=<PlanWall>[];
      for(final w in f.walls){
        final a=f.nodeById(w.startNodeId)!,b=f.nodeById(w.endNodeId)!;
        final dx=p.x-start.xMm,dy=p.y-start.yMm,d2=dx*dx+dy*dy;
        if(d2<1)throw StateError('Нулевая длина.');
        double t(PlanNode n)=>((n.xMm-start.xMm)*dx+(n.yMm-start.yMm)*dy)/d2;
        bool on(PlanNode n)=>((n.xMm-start.xMm)*dy-(n.yMm-start.yMm)*dx).abs()<.5*math.sqrt(d2);
        if(on(a)&&on(b)&&(math.min(1.0,math.max(t(a),t(b)))-math.max(0.0,math.min(t(a),t(b))))*math.sqrt(d2)>.5)
          throw StateError('Стены накладываются друг на друга.');
      }
      final expected=math.sqrt(math.pow(p.x-start.xMm,2)+math.pow(p.y-start.yMm,2));
      start=GeometryService.addWallFromNode(f,startNodeId:start.id,endPoint:p,
        thicknessMm:thickness,type:wall?.type??WallType.partition,material:wall?.material??WallMaterial.drywall,
        endpointCaptureMm:.5,endpointRoundingMm:0,newlyDrawnWalls:drawn);
      if((drawn.fold<double>(0,(n,w)=>n+f.wallLengthMm(w))-expected).abs()>1)throw StateError('Слишком близко к соседнему узлу. Измените координаты.');
      if(drawn.isEmpty)throw StateError('Стена уже существует.');
      for(final w in drawn){
        w.heightOverrideMm=wall?.heightOverrideMm;
        w.projectLayer=layer;
        w.demolition=layer==ProjectLayer.demolition;
      }
    }
    return f;
  }
}

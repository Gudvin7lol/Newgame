import 'dart:math' as math;
import '../models/models.dart';
import 'wall_limits.dart';
import 'geometry_service.dart';
import 'survey_geometry.dart';

class ArchitecturalEdit{
  static const items=['Колонна','Круглая колонна','Пилон','Вентшахта','Короб','Балка','Подиум','Понижение потолка'];
  static FloorPlan insert(FloorPlan original,int kind,List<double> values){
    final f=FloorPlan.fromJson(original.toJson());
    final x=values[0],y=values[1],w=values[2],d=kind==1?w:values[3],h=values[4];
    final top=kind==5||kind==7;
    if(values.any((v)=>!v.isFinite||v.abs()>1000000)||w<20||d<20||h<5||h>f.defaultHeightMm||w>50000||d>50000)throw StateError('Проверьте габариты и высоту этажа');
    f.planObjects.add(PlanObject(id:'structure-${DateTime.now().microsecondsSinceEpoch}',xMm:x,yMm:y,widthMm:w,depthMm:d,heightMm:h,
      rotationDeg:values[5],label:items[kind],catalogId:'architecture.$kind',elevationMm:top?f.defaultHeightMm-h:0,
      type:kind<3?PlanObjectType.column:kind==5?PlanObjectType.beam:kind==7?PlanObjectType.ceilingZone:PlanObjectType.box));
    return f;
  }

  static FloorPlan profile(FloorPlan original,String id,List<double> values){
    final f=FloorPlan.fromJson(original.toJson());
    final wall=f.wallById(id)!;
    final len=f.wallLengthMm(wall);
    final start=values[0],span=values[1],depth=values[2],bevel=values[3],thickness=values[4];
    if(wall.isCurved||wall.lockLength||wall.lockDirection||wall.openings.isNotEmpty||f.electricalPoints.any((p)=>p.wallId==id))
      throw StateError('Выберите прямую свободную стену без фиксации, электрики и проёмов');
    if(values.any((a)=>!a.isFinite)||start<minWallMm||span<minWallMm||start+span>len-minAxisMm||bevel<0||2*bevel>span-minAxisMm||
        thickness<30||thickness>1500||depth.abs()>30000||depth!=0&&depth.abs()<minWallMm||depth==0&&bevel!=0)throw StateError('Проверьте края, скосы и толщину. Минимальный участок 1 мм');
    final a=SurveyGeometry.node(f,wall.startNodeId),b=SurveyGeometry.node(f,wall.endNodeId);
    final u=(b-a)*(1.0/len),v=Vertex(-u.y,u.x);
    final points=[a,a+u*start,if(depth!=0)...[a+u*(start+bevel)+v*depth,a+u*(start+span-bevel)+v*depth],a+u*(start+span),b];
    final prefix='detail-${DateTime.now().microsecondsSinceEpoch}';
    final ids=[wall.startNodeId,for(int i=1;i<points.length-1;i++)'$prefix-$i',wall.endNodeId];
    for(int i=1;i<points.length-1;i++)f.nodes.add(PlanNode(id:ids[i],xMm:points[i].x,yMm:points[i].y));
    f.walls.remove(wall);
    for(int i=0;i<points.length-1;i++){
      final mid=i==points.length~/2-1;
      final piece=wall.copyWith(id:mid?id:'$prefix-w$i',startNodeId:ids[i],endNodeId:ids[i+1]);
      if(mid)piece.thicknessMm=thickness;
      for(final other in f.walls){
        if(other.startNodeId==ids[i]||other.endNodeId==ids[i]||other.startNodeId==ids[i+1]||other.endNodeId==ids[i+1])continue;
        final c=SurveyGeometry.node(f,other.startNodeId),d=SurveyGeometry.node(f,other.endNodeId);
        final p=points[i],q=points[i+1];
        if(math.max(math.min(c.x,d.x),math.min(p.x,q.x))<=math.min(math.max(c.x,d.x),math.max(p.x,q.x))&&
          math.max(math.min(c.y,d.y),math.min(p.y,q.y))<=math.min(math.max(c.y,d.y),math.max(p.y,q.y))&&
          SurveyGeometry.cross(d-c,p-c)*SurveyGeometry.cross(d-c,q-c)<=0&&SurveyGeometry.cross(q-p,c-p)*SurveyGeometry.cross(q-p,d-p)<=0)throw StateError('Контур пересечёт другую стену');
      }
      f.walls.add(piece);
    }
    if(GeometryService.roomFaces(f).length!=GeometryService.roomFaces(original).length)throw StateError('Контур разомкнётся');
    return f;
  }
}

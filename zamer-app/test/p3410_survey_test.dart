import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/survey_geometry.dart';

void main(){
  test('L-shaped room retains its recess with measured diagonal lengths',(){
    final floor=FloorPlan(id:'f',name:'Этаж');
    const points=[(0,0),(5000,0),(5000,1700),(2200,1700),(2200,4200),(0,4200)];
    for(int i=0;i<points.length;i++){
      floor.nodes.add(PlanNode(id:'n$i',xMm:points[i].$1.toDouble(),yMm:points[i].$2.toDouble()));
      floor.walls.add(PlanWall(id:'w$i',startNodeId:'n$i',endNodeId:'n${(i+1)%points.length}'));
    }
    final face=GeometryService.roomFaces(floor).single;
    for(final l in SurveyLine.lines(face)){
      l.record(floor,l.mm*1.1,DimensionSource.manual);
    }
    final changed=SurveyGeometry.preview(floor,face);
    expect(GeometryService.roomFaces(changed).single.areaM2,closeTo(face.areaM2*1.21,.01));
    expect(floor.nodes[1].xMm,5000);
  });
}

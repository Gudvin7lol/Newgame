import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/inside_chain.dart';
import 'package:zamer_app/services/room_interior_dimensions_service.dart';
import 'package:zamer_app/services/wall_drawing_service.dart';
import 'package:zamer_app/services/wall_length_edit_service.dart';
import 'package:zamer_app/services/architectural_edit.dart';
import 'package:zamer_app/services/precision_plan.dart';
import 'package:zamer_app/services/node_move_constraint_service.dart';

typedef P = math.Point<double>;

FloorPlan _measure(List<P> points, List<double> widths) {
  var f = FloorPlan(id:'test',name:'Обмер');
  var start = GeometryService.ensureAnchor(f, points.first, captureMm:.01, newNodeRoundingMm:0).id;
  for (var i = 0; i < points.length; i++) {
    final drawn = <PlanWall>[];
    final end = points[(i+1)%points.length];
    final length = end.distanceTo(points[i]);
    final node = GeometryService.addWallFromNode(f, startNodeId:start,endPoint:end,
        thicknessMm:widths[i%widths.length],type:WallType.partition,
        material:WallMaterial.drywall, endpointCaptureMm:.001,
        endpointRoundingMm:0, newlyDrawnWalls:drawn);
    final room = InsideChain.append(f, drawn.single, typedMm:length);
    expect(room != null, i == points.length-1);
    start=node.id;
    f=FloorPlan.fromJson(f.toJson());
  }
  final room=GeometryService.roomFaces(f).single;
  for (final p in points) {
    expect(room.innerPolygon.any((v)=>v.distanceTo(p)<.001),isTrue,reason:'corner $p');
  }
  expect(f.walls.any((w)=>w.insideDraft),isFalse);
  expect(f.dimensionRecords.length,points.length);
  return f;
}

void main(){
  test('4 by 3 metres on the inside, both windings, mixed thicknesses',(){
    const p=[P(0,0),P(4000,0),P(4000,3000),P(0,3000)];
    for(final pts in [p,p.reversed.toList()]){
      final f=_measure(pts,[300,100,150,200]);
      final face=GeometryService.roomFaces(f).single;
      expect(face.areaM2,closeTo(12,1e-8));
      expect(face.perimeterM,closeTo(14,1e-8));
      expect(f.wallLengthMm(f.walls.first),closeTo(4150,.001));
      expect(GeometryService.roomNetWallAreaM2(f,face),closeTo(37.8,1e-8));
    }
  });
  test('angled inside corner and concave return keep their actual readings',(){
    _measure(const [P(0,0),P(4000,0),P(4000,2600),P(3600,3000),P(0,3000)],[100,130,180]);
    for(final small in [1.0,12.0,45.0,80.0,119.0]){
      final f=_measure([const P(0,0),const P(4000,0),const P(4000,2000),
        P(4000-small,2000),P(4000-small,3000),const P(0,3000)],[100]);
      expect(RoomInteriorDimensionsService.forFloor(f).any((d)=>(d.lengthMm-small).abs()<.001),isTrue);
    }
  });
  test('1 mm short leg survives edit, split and normalization',(){
    final f=PrecisionPlan.preview(FloorPlan(id:'f',name:'f'),PlanEdit.room,[0,0,4000,3000,100,0]);
    final wall=f.walls.first;
    final cut=GeometryService.divideWall(f,wall,1);
    expect(f.nodeDegree(cut.id),2);
    GeometryService.normalizeIntersections(f);
    expect(GeometryService.roomFaces(f).single.areaM2,closeTo(12,.001));
    expect(f.walls.any((w)=>f.wallLengthMm(w)==1),isTrue);
    final g=ArchitecturalEdit.profile(f,f.walls.firstWhere((w)=>f.wallLengthMm(w)>3000).id,[800,850,40,0,100]);
    expect(g.walls.where((w)=>f.wallById(w.id)==null && g.wallLengthMm(w)==40).length,2);
  });
  test('80 mm isolated wall can be resized via its free end and 0 remains invalid',(){
    final f=FloorPlan(id:'f',name:'f');
    final n=GeometryService.ensureAnchor(f,const P(0,0));
    final end=GeometryService.addWallFromNode(f,startNodeId:n.id,endPoint:const P(80,0),type:WallType.partition,
      thicknessMm:100,material:WallMaterial.drywall,endpointCaptureMm:.001);
    final r=NodeMoveConstraintService.evaluate(f,nodeId:end.id,destination:const P(15,0));
    expect(r.isValid,isTrue);
    expect(WallLengthEditService.minLengthMm,1);
    expect(()=>WallDrawingService.lengthEndpoint(start:const P(0,0),lengthMm:0,angleDegrees:0),throwsArgumentError);
    expect(WallDrawingService.lengthEndpoint(start:const P(0,0),lengthMm:1,angleDegrees:0),const P(1,0));
  });
}

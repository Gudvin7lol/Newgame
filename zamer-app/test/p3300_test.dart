import 'package:zamer_app/services/engineering_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/placement.dart';
import 'package:zamer_app/services/space_check_service.dart';

PlanObject item(String id)=>PlanObject(id:id,type:PlanObjectType.furniture,xMm:0,yMm:0);
void main(){
  final floor=FloorPlan(id:'A',name:'A');
  test('Row follows the rotated back plane and preserves material zones',(){
    final anchor=item('anchor')..rotationDeg=90..topFinish='oak';
    final row=cabinetRun(anchor,[item('a')..depthMm=800,item('b')],false,'g');
    expect(row.first.xMm,closeTo(-100,.001));
    expect(row.last.yMm,closeTo(1200,.001));
    expect(PlanObject.fromJson(row.first.toJson()).topFinish,'oak');
    expect(row.first.bundle,'g');
  });
  test('Vertical legs affect takeoff but not drainage fall',(){
    final route=ServiceRun(id:'run',type:ServiceRunType.drain,startRiseMm:200,endRiseMm:300,
      slopePct:2,points:[ServiceVertex(0,0),ServiceVertex(3000,0),ServiceVertex(3000,0),ServiceVertex(3000,1000)]);
    final saved=ServiceRun.fromJson(route.toJson());
    expect(saved.fallMm,80);
    expect(saved.installedM,closeTo(4.5008,.00001));
    expect(saved.bends,{90:3});
    final plan=FloorPlan(id:'p',name:'P',serviceRuns:[saved]);
    expect(EngineeringService.routeLengths(plan)[ServiceRunType.drain],4.5);
  });
  test('Rotated resize anchors opposite corner',(){
    final start=item('1')..rotationDeg=90;
    final live=PlanObject.fromJson(start.toJson());
    expect(resizeCorner(floor,live,start,const Offset(1,1),const Offset(-100,200)),isTrue);
    expect([live.widthMm,live.depthMm],[800,700]);
    expect(live.xMm,closeTo(-50,0.001));
    expect(live.yMm,closeTo(100,0.001));
    live.pinned=true;
    expect(resizeCorner(floor,live,start,const Offset(1,1),Offset.zero),isFalse);
  });
  test('Copies preserve offsets and form a separate group',(){
    final a=item('a')..bundle='old', b=item('b')..bundle='old'..xMm=700;
    final copy=copySet(floor,[a,b],'new');
    expect(copy.last.xMm-copy.first.xMm,700);
    expect(copy.first.bundle,copy.last.bundle);
    expect(copy.first.bundle,isNot('old'));
    expect(copy.first.id,isNot(copy.last.id));
    expect(a.xMm,0);
  });
  test('Thin rug and overhead storage do not clash with furniture',(){
    final a=item('a'),b=item('b');
    expect(SpaceCheckService.overlappingVolumePairs(a,b),isNotEmpty);
    b.elevationMm=900;
    expect(SpaceCheckService.overlappingVolumePairs(a,b),isEmpty);
    b..elevationMm=0..catalogId='zm_dec03'..heightMm=14;
    expect(SpaceCheckService.overlappingVolumePairs(a,b),isEmpty);
  });
}

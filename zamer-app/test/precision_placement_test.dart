import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/placement.dart';

void main(){
 late FloorPlan f;
 late PlanObject o;
 setUp((){
   f=FloorPlan(id:'A',name:'А',nodes:[PlanNode(id:'a',xMm:0,yMm:0),PlanNode(id:'b',xMm:0,yMm:4500)],
    walls:[PlanWall(id:'w',startNodeId:'b',endNodeId:'a',thicknessMm:200)]);
   o=PlanObject(id:'a',type:PlanObjectType.furniture,xMm:1300,yMm:900,widthMm:1000,depthMm:400);
   f.planObjects.add(o);
 });
 test('150 mm from finished wall at 0 and 90 degrees',(){
   expect(clearances(f,o).single.mm,700);
   o.rotationDeg=90;
   expect(clearances(f,o).single.mm,closeTo(1000,.001));
   expect(setGap(f,o,clearances(f,o).single,150),isTrue);
   expect(o.xMm,closeTo(450,.01));
   expect(clearances(f,o).single.mm,closeTo(150,.01));
 });
 test('Reject an entire set when the second cabinet hits a partition',(){
   o.bundle='k';
   final b=PlanObject.fromJson({...o.toJson(),'id':'b','xMm':620,'yMm':1900});
   f.planObjects.add(b);
   expect(transformSet(f,members(f,o),(v)=>centerOf(v)-const Offset(200,0)),isFalse);
   expect(o.xMm,1300);expect(b.xMm,620);
   b.pinned=true;
   expect(turnSet(f,o,15),isFalse);
   final clone=FloorPlan.fromJson(f.toJson());
   expect(clone.planObjects.last.pinned,isTrue);
   expect(members(clone,clone.planObjects.first).length,2);
 });
 test('Adjacent edges stick without aligning centres',(){
   f.planObjects.add(PlanObject.fromJson({...o.toJson(),'id':'b','xMm':2304}));
   expect(magnet(f,o,8),const Offset(4,0));
 });
}

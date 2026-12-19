import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/widgets/electrical_plan_painter.dart';
import 'package:zamer_app/models/models.dart';
import 'electrical_assigned_datums_p10_test.dart' show assignmentFixture;

void main() {
  test('P20.7 detailed labels stay local or are omitted in dense view', () {
    final floor=assignmentFixture();
    for(var i=0;i<15;i++){
      floor.electricalPoints.add(ElectricalPoint(id:'dense-$i',
        type:ElectricalPointType.socket,xMm:200+i*200,yMm:200,
        heightMm:300,wallId:'w',wallSide:1));
    }
    final p=ElectricalPlanPainter(floor:floor,scale:.08,
      origin:const Offset(20,200),selectedPointId:'socket',
      showMountingDimensions:true,detailedMountingDimensions:true);
    final layouts=p.dimensionLayouts(const Size(390,600));
    expect(layouts,isNotEmpty);
    for(final d in layouts){
      if(d.heightRect!=Rect.zero){
        expect((d.heightRect.center-(d.pointCenter+const Offset(0,36))).distance,lessThanOrEqualTo(72.001));
      }
      if(d.distanceRect!=Rect.zero){
        expect((d.distanceRect.center-(d.lineA+d.lineB)/2).distance,lessThanOrEqualTo(72.001));
      }
      if(d.baseRect!=Rect.zero){
        expect((d.baseRect.center-d.lineA).distance,lessThanOrEqualTo(72.001));
      }
    }
  });
}

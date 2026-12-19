import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_light_control_service.dart';
import 'package:zamer_app/main_electrical_lab.dart';

void main(){
  FloorPlan floor(){
    final f=electricalLabFixture();
    for(final (id,variant) in [('endA','switch.twoWay'),('cross','switch.intermediate'),('endB','switch.twoWay')]){
      f.electricalPoints.add(ElectricalPoint(id:id,type:ElectricalPointType.switchPoint,xMm:500,yMm:0,deviceCatalogId:variant));
    }
    return f;
  }
  ElectricalLightControlRef ref(FloorPlan f,String id)=>ElectricalLightControlService.options(f.electricalPoints.firstWhere((p)=>p.id==id)).single.ref;
  ElectricalLightGroup group(FloorPlan f,List<String> extra)=>ElectricalLightGroup(id:'chain',name:'Коридор',pointId:'endA',mechanismId:'m1',channel:1,lightIds:['l1'],additionalControllers:extra.map((id)=>ref(f,id)));
  test('P22.3 two-way pair and intermediate parity from every controller',(){
    final f=floor();final before=f.toJson();
    final next=ElectricalLightControlService.put(f,group(f,['cross','endB']));
    expect(f.toJson(),before);
    final saved=next.lightGroups.single;
    expect(saved.controllers.length,3);
    expect(FloorPlan.fromJson(next.toJson()).toJson(),next.toJson());
    var active=<String>{};
    for(final c in saved.controllers){
      active=ElectricalLightControlService.actuate(next,active,saved.id,c);
    }
    expect(ElectricalLightControlService.litIds(next,active),{'l1'});
    active=ElectricalLightControlService.actuate(next,active,saved.id,saved.controllers.last);
    expect(active,isEmpty);
    expect(ElectricalLightControlService.pointInUse(next,'cross'),isTrue);
  });
  test('P22.3 incomplete and misplaced intermediate rejected',(){
    final f=floor();
    expect(()=>ElectricalLightControlService.put(f,group(f,[])),throwsFormatException);
    expect(()=>ElectricalLightControlService.put(f,group(f,['endB','cross'])),throwsFormatException);
    expect(()=>ElectricalLightControlService.put(f,group(f,['cross','cross','endB'])),throwsFormatException);
    final n=ElectricalLightControlService.put(f,group(f,['endB']));
    expect(n.lightGroups.single.controllers.length,2);
  });
}

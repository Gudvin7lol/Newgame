import '../models/models.dart';
import '../models/electrical_network.dart';
import '../models/electrical_route_3d.dart';
import 'electrical_route_service.dart';
import 'electrical_light_control_service.dart';
import 'electrical_plan_tools.dart';

abstract final class MasterLight {
  static Set<String> targets(FloorPlan floor,String id){
    final list=floor.electricalDesignDraft?.masters[id];
    if(list==null)return {};
    return ElectricalLightControlService.validGroups(floor)
      .where((g)=>list.isEmpty || list.contains(g.id)).map((g)=>g.id).toSet();
  }
  static Set<String> toggle(Set<String> active,Set<String> groups)=>
    active.any(groups.contains)?active.difference(groups):active.union(groups);
}

class SignalPlan {
  SignalPlan(FloorPlan source,double x,double y,{ElectricalPoint? hub}):preview=FloorPlan.fromJson(source.toJson()){
    final net=preview.electricalNetwork??=ElectricalNetwork();
    final weak=net.circuits.where((c)=>c.kind==ElectricalCircuitKind.lowVoltage).map((c)=>c.id).toSet();
    final ids={for(final p in preview.electricalPoints)p.id,for(final c in net.circuits)c.id,
      for(final c in net.cables)c.id,for(final r in net.routes3d)r.id};
    var serial=0;
    String fresh(){
      while(!ids.add('signal-${++serial}')){}
      return 'signal-$serial';
    }
    if(hub!=null && (hub.type!=ElectricalPointType.junctionBox ||
      net.cables.any((c)=>(c.fromPointId==hub.id||c.toPointId==hub.id)&&!weak.contains(c.circuitId)) ||
      preview.electricalRuns.any((r)=>r.startPointId==hub.id||r.endPointId==hub.id))){
      throw const FormatException('Выбери свободную коробку или нажми на пустое место для нового узла.');
    }
    hubId=hub?.id??fresh();
    if(hub==null)preview.electricalPoints.add(ElectricalPoint(id:hubId,type:ElectricalPointType.junctionBox,
      xMm:x,yMm:y,heightMm:preview.defaultHeightMm,deviceCatalogId:'box.ceiling',
      label:'Слаботочный узел',circuit:'',modules:[ElectricalModuleType.blank]));
    for(final point in preview.electricalPoints){
      for(final tv in [false,true]){
        final spec=tv?PlanCables.tv:PlanCables.data;
        final count=point.type==ElectricalPointType.frame?
          point.modules.where((m)=>m==(tv?ElectricalModuleType.tv:ElectricalModuleType.data)).length:
          point.type==(tv?ElectricalPointType.tvSocket:ElectricalPointType.dataSocket)?1:0;
        if(count==0)continue;
        final existing=net.cables.where((c)=>weak.contains(c.circuitId) &&
          (c.fromPointId==point.id||c.toPointId==point.id) &&
          (c.cableSpec==spec||(!tv && c.cableSpec=='U/UTP Cat 6'))).length;
        for(var port=existing;port<count;port++){
          final id=fresh();
          final title='${tv?"ТВ":"Интернет"} · ${point.label.isEmpty?point.id:point.label} · ${port+1}';
          net.circuits.add(ElectricalCircuitRecord(id:id,name:title,kind:ElectricalCircuitKind.lowVoltage));
          final c=ElectricalCableRecord(id:fresh(),circuitId:id,fromPointId:hubId,toPointId:point.id,
            cableSpec:spec,description:title,cores:[for(var i=1;i<=(tv?2:8);i++)
              ElectricalCableCore(id:'$i',purpose:tv&&i==2?ElectricalCorePurpose.shield:ElectricalCorePurpose.signal,
                mark:tv?(i==2?'Экран':'Сигнал'):'$i')]);
          net.cables.add(c);
          final route=ElectricalRouteService.planeCandidate(preview,c,planeZMm:preview.defaultHeightMm,
            planeMethod:ElectricalInstallationMethod.aboveCeiling,xFirst:tv,routeId:fresh(),followPoints:true);
          ElectricalRouteService.upsertForCable(preview,net,c.id,route);
          if(tv){television++;}else{data++;}
        }
      }
    }
    if(data+television==0)throw const FormatException('Нет свободных портов ТВ или интернета.');
  }
  late final String hubId;
  final FloorPlan preview;
  int data=0,television=0;
}

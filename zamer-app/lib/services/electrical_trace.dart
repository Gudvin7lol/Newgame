import 'dart:math' as math;
import '../models/models.dart';
import '../models/electrical_network.dart';
import '../models/electrical_route_3d.dart';
import 'electrical_route_service.dart';

class CableTrace {
  CableTrace(FloorPlan floor,String? id,{String? filter,bool? signalOnly}){
    final net=floor.electricalNetwork;
    if(id==null || net==null)return;
    final points={id};
    for(final g in floor.lightGroups){
      if(g.usesPoint(id)||g.lightIds.contains(id)){
        points.addAll(g.lightIds);
        points.addAll(g.controllers.map((v)=>v.pointId));
      }
    }
    bool touches(ElectricalCableRecord c)=>c.fromPointId==id||c.toPointId==id;
    final weak=net.circuits.where((c)=>c.kind==ElectricalCircuitKind.lowVoltage).map((c)=>c.id).toSet();
    final candidates=net.cables.where((c)=>(filter==null || c.circuitId==filter) &&
      (signalOnly==null || signalOnly==weak.contains(c.circuitId)));
    for(final c in candidates.where(touches)) { circuits.add(c.circuitId); }
    if(circuits.isEmpty){
      for(final c in candidates){
        if(points.contains(c.fromPointId)||points.contains(c.toPointId)) circuits.add(c.circuitId);
      }
    }
    final paths={for(final p in net.routes3d)p.id:p};
    for(final c in [...candidates.where(touches),...candidates.where((c)=>!touches(c))]){
      if(!circuits.contains(c.circuitId)) continue;
      final path=paths[c.route3dId];
      if(path==null) continue;
      try{ ElectricalRouteService.measureCable(floor,c); }on FormatException{ continue; }
      cables.add(c);
      routes[c.id]=path;
    }
  }
  final circuits=<String>{};
  final cables=<ElectricalCableRecord>[];
  final routes=<String,ElectricalRoute3d>{};
  ElectricalCableRecord? current(String? chosen)=>cables.where((c)=>c.id==chosen).firstOrNull??cables.firstOrNull;
  static String leg(ElectricalRouteVertex a,ElectricalRouteVertex b){
    final vertical=a.xMm==b.xMm&&a.yMm==b.yMm;
    final direction=vertical?(b.zMm>a.zMm?'↑ ':'↓ '):a.zMm!=b.zMm?'↗ ':'';
    return '$direction${a.distanceTo(b).round()} мм';
  }

  /// Shortest normal to a parallel straight wall face at segment midpoint.
  static math.Point<double>? wallFace(FloorPlan f,ElectricalRouteVertex a,ElectricalRouteVertex b){
    final start=math.Point(a.xMm,a.yMm),end=math.Point(b.xMm,b.yMm);
    final mid=(start+end)*.5,delta=end-start;
    if(delta.magnitude<1 || a.zMm!=b.zMm)return null;
    math.Point<double>? best;
    for(final wall in f.walls){
      if(wall.isCurved||wall.demolition||wall.projectLayer==ProjectLayer.demolition) continue;
      final u=f.nodeById(wall.startNodeId),v=f.nodeById(wall.endNodeId);
      if(u==null||v==null)continue;
      final x=math.Point(u.xMm,u.yMm),axis=math.Point(v.xMm,v.yMm)-x;
      if(axis.magnitude<1 || (delta.x*axis.y-delta.y*axis.x).abs()>1e-6*axis.magnitude*delta.magnitude)continue;
      final q=mid-x;
      final t=(q.x*axis.x+q.y*axis.y)/(axis.x*axis.x+axis.y*axis.y);
      if(t<0||t>1)continue;
      final normal=x+axis*t-mid;
      final gap=normal.magnitude-wall.thicknessMm/2;
      if(gap<=0 || (best!=null && gap>=best.distanceTo(mid)))continue;
      best=mid+normal*(gap/normal.magnitude);
    }
    return best;
  }
}

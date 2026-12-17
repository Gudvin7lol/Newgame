import '../models/models.dart';
import 'electrical_device_catalog.dart';
import 'electrical_mechanism_edit.dart';

class ElectricalLightControlOption {
  const ElectricalLightControlOption(this.pointId,this.mechanismId,this.channel,this.name);
  final String pointId,mechanismId,name;
  final int channel;
  bool matches(ElectricalLightGroup g)=>pointId==g.pointId&&mechanismId==g.mechanismId&&channel==g.channel;
}

/// P22.1 direct logical control only; no physical circuits are edited.
class ElectricalLightControlService {
  static bool isLight(ElectricalPoint p)=>p.type==ElectricalPointType.ceilingLight||p.type==ElectricalPointType.wallLight;
  static bool pointInUse(FloorPlan f,String id)=>f.lightGroups.any((g)=>g.pointId==id||g.lightIds.contains(id));
  static List<ElectricalLightControlOption> options(ElectricalPoint original){
    if(!ElectricalMechanismEdit.supported(original))return [];
    final p=ElectricalPoint.fromJson(original.toJson());
    try{ElectricalMechanismEdit.initialize(p);}on FormatException{return [];}
    final result=<ElectricalLightControlOption>[];
    for(var i=0;i<p.mechanismRecords.length;i++){
      final r=p.mechanismRecords[i];
      if(r.module!=ElectricalModuleType.switch1&&r.module!=ElectricalModuleType.switch2)continue;
      final v=ElectricalDeviceCatalog.byId(r.catalogId);
      // Specialized control mechanisms require their own later logical model.
      if(r.catalogId!=null&&!const ['switch.one','switch.two','switch.three'].contains(r.catalogId))continue;
      final count=v?.controlChannels??(r.module==ElectricalModuleType.switch2?2:1);
      final title=p.label.trim().isEmpty?p.type.label:p.label;
      for(var c=1;c<=count;c++){
        final label=r.label.trim().isEmpty?'Механизм ${i+1}':r.label;
        result.add(ElectricalLightControlOption(p.id,r.id,c,'$title · $label · клавиша $c'));
      }
    }
    return result;
  }

  static String? problem(FloorPlan f,ElectricalLightGroup g){
    if(g.id.isEmpty||g.name.trim().isEmpty||g.lightIds.isEmpty)return 'Укажи название и хотя бы один светильник.';
    final controllers=f.electricalPoints.where((p)=>p.id==g.pointId).toList();
    if(controllers.length!=1||!options(controllers.single).any((o)=>o.matches(g)))return 'Механизм или клавиша недоступны.';
    if(g.lightIds.toSet().length!=g.lightIds.length)return 'Повторяющийся светильник.';
    for(final id in g.lightIds){
      final points=f.electricalPoints.where((p)=>p.id==id).toList();
      if(points.length!=1||!isLight(points.single))return 'Светильник удалён или изменён.';
    }
    for(final other in f.lightGroups){
      if(other.id==g.id)continue;
      if(other.pointId==g.pointId&&other.mechanismId==g.mechanismId&&other.channel==g.channel)return 'Эта клавиша уже управляет группой.';
      if(other.lightIds.any(g.lightIds.contains))return 'Один из светильников уже относится к другой группе.';
    }
    return null;
  }

  /// Only valid and uniquely identified groups participate in the preview.
  static List<ElectricalLightGroup> validGroups(FloorPlan f){
    final counts=<String,int>{};
    for(final g in f.lightGroups){counts[g.id]=(counts[g.id]??0)+1;}
    return f.lightGroups.where((g)=>counts[g.id]==1&&problem(f,g)==null).toList(growable:false);
  }

  /// Session-local logical state. These operations never mutate the project.
  static Set<String> toggle(FloorPlan f,Set<String> active,String groupId){
    final valid=validGroups(f).map((g)=>g.id).toSet();
    final next=active.intersection(valid);
    if(valid.contains(groupId)){
      if(!next.add(groupId))next.remove(groupId);
    }
    return next;
  }

  static Set<String> litIds(FloorPlan f,Set<String> active)=>
    validGroups(f).where((g)=>active.contains(g.id)).expand((g)=>g.lightIds).toSet();

  /// Initialize mechanism identities only in detached proposal; commit atomically.
  static FloorPlan put(FloorPlan f,ElectricalLightGroup g){
    final copy=FloorPlan.fromJson(f.toJson());
    final matches=copy.lightGroups.where((x)=>x.id==g.id).length;
    if(matches>1)throw const FormatException('Повторяющийся идентификатор группы.');
    final issue=problem(copy,g);
    if(issue!=null)throw FormatException(issue);
    final controller=copy.electricalPoints.singleWhere((p)=>p.id==g.pointId);
    ElectricalMechanismEdit.initialize(controller);
    final i=copy.lightGroups.indexWhere((x)=>x.id==g.id);
    final record=ElectricalLightGroup.fromJson(g.toJson());
    if(i<0){copy.lightGroups.add(record);}else{copy.lightGroups[i]=record;}
    return copy;
  }
  static String? editProblem(FloorPlan f,ElectricalPoint next){
    for(final g in f.lightGroups){
      if(g.pointId==next.id&&!options(next).any((o)=>o.matches(g)))return 'Механизм связан с группой света. Сначала измени группу.';
      if(g.lightIds.contains(next.id)&&!isLight(next))return 'Светильник связан с группой света.';
    }
    return null;
  }
}

import '../models/models.dart';
import 'electrical_device_catalog.dart';
import 'electrical_mechanism_edit.dart';

enum ElectricalLightControlKind { direct, twoWay, intermediate, dimmer, button }

class ElectricalLightControlOption {
  const ElectricalLightControlOption(this.pointId,this.mechanismId,this.channel,this.name,{this.kind=ElectricalLightControlKind.direct});
  final String pointId,mechanismId,name;
  final int channel;
  final ElectricalLightControlKind kind;
  ElectricalLightControlRef get ref=>ElectricalLightControlRef(pointId,mechanismId,channel);
  bool matches(ElectricalLightGroup g)=>g.controllers.any(ref.same);
}

/// P22.1 direct logical control only; no physical circuits are edited.
class ElectricalLightControlService {
  static bool isLight(ElectricalPoint p)=>p.type==ElectricalPointType.ceilingLight||p.type==ElectricalPointType.wallLight;
  static bool pointInUse(FloorPlan f,String id)=>f.lightGroups.any((g)=>g.usesPoint(id)||g.lightIds.contains(id));
  static List<ElectricalLightControlOption> options(ElectricalPoint original){
    if(!ElectricalMechanismEdit.supported(original))return [];
    final p=ElectricalPoint.fromJson(original.toJson());
    try{ElectricalMechanismEdit.initialize(p);}on FormatException{return [];}
    final result=<ElectricalLightControlOption>[];
    for(var i=0;i<p.mechanismRecords.length;i++){
      final r=p.mechanismRecords[i];
      if(r.module!=ElectricalModuleType.switch1&&r.module!=ElectricalModuleType.switch2)continue;
      final v=ElectricalDeviceCatalog.byId(r.catalogId);
      final kind=switch(r.catalogId){
        'switch.twoWay'||'switch.twoWayDouble'=>ElectricalLightControlKind.twoWay,
        'switch.intermediate'=>ElectricalLightControlKind.intermediate,
        'switch.dimmer'=>ElectricalLightControlKind.dimmer,
        'switch.button'=>ElectricalLightControlKind.button,
        null||'switch.one'||'switch.two'||'switch.three'=>ElectricalLightControlKind.direct,
        _=>null,
      };
      if(kind==null)continue;
      final count=v?.controlChannels??(r.module==ElectricalModuleType.switch2?2:1);
      final title=p.label.trim().isEmpty?p.type.label:p.label;
      for(var c=1;c<=count;c++){
        final label=r.label.trim().isEmpty?'Механизм ${i+1}':r.label;
        result.add(ElectricalLightControlOption(p.id,r.id,c,'$title · $label · клавиша $c',kind:kind));
      }
    }
    return result;
  }

  static ElectricalLightControlKind? kindFor(FloorPlan f,ElectricalLightControlRef ref){
    final points=f.electricalPoints.where((p)=>p.id==ref.pointId).toList();
    if(points.length!=1)return null;
    return options(points.single).where((o)=>o.ref.same(ref)).firstOrNull?.kind;
  }

  /// Preview is the parity of all actuations, not a physical wiring model.
  static Set<String> actuate(FloorPlan f,Set<String> active,String groupId,ElectricalLightControlRef controller){
    final group=validGroups(f).where((g)=>g.id==groupId).firstOrNull;
    if(group==null||!group.controllers.any(controller.same))return active.intersection(validGroups(f).map((g)=>g.id).toSet());
    return toggle(f,active,groupId);
  }

  static String? problem(FloorPlan f,ElectricalLightGroup g){
    if(g.controllers.any((r)=>f.electricalDesignDraft?.masters.containsKey(r.pointId)==true))
      return 'Сначала отключи режим «Мастер» в карточке выключателя.';
    if(g.id.isEmpty||g.name.trim().isEmpty||g.lightIds.isEmpty)return 'Укажи название и хотя бы один светильник.';
    final refs=g.controllers;
    final kinds=<ElectricalLightControlKind>[];
    for(var i=0;i<refs.length;i++){
      final ref=refs[i];
      if(refs.take(i).any(ref.same))return 'Клавиша указана дважды.';
      final kind=kindFor(f,ref);
      if(kind==null)return 'Механизм или клавиша недоступны.';
      kinds.add(kind);
    }
    final direct=kinds.length==1&&[ElectricalLightControlKind.direct,ElectricalLightControlKind.dimmer].contains(kinds.single);
    final multi=kinds.length>=2&&kinds.first==ElectricalLightControlKind.twoWay&&
      kinds.last==ElectricalLightControlKind.twoWay&&
      kinds.skip(1).take(kinds.length-2).every((k)=>k==ElectricalLightControlKind.intermediate);
    if (multi && refs.map((r) => r.pointId).toSet().length != refs.length) {
      return 'Для управления из разных мест выбери разные точки.';
    }
    final impulse=kinds.isNotEmpty&&kinds.every((k)=>k==ElectricalLightControlKind.button);
    if(!direct&&!multi&&!impulse)return 'Нужна совместимая группа: обычная, проходная, диммер или кнопки реле.';
    if(impulse&&(g.relayId==null||g.relayId!.trim().isEmpty))return 'Для кнопок укажи импульсное реле.';
    if(!impulse&&g.relayId!=null)return 'Импульсное реле требует кнопочного управления.';
    if(g.lightIds.toSet().length!=g.lightIds.length)return 'Повторяющийся светильник.';
    for(final id in g.lightIds){
      final points=f.electricalPoints.where((p)=>p.id==id).toList();
      if(points.length!=1||!isLight(points.single))return 'Светильник удалён или изменён.';
    }
    for(final other in f.lightGroups){
      if(other.id==g.id)continue;
      if(g.relayId!=null&&other.relayId==g.relayId)return 'Реле уже назначено другой группе.';
      if(other.controllers.any((r)=>refs.any(r.same)))return 'Эта клавиша уже управляет группой.';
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

  static bool isImpulse(FloorPlan f,ElectricalLightGroup g)=>g.relayId!=null&&g.controllers.every((r)=>kindFor(f,r)==ElectricalLightControlKind.button);

  static bool isDimmer(FloorPlan f,ElectricalLightGroup g)=>
      g.controllers.length==1&&kindFor(f,g.controllers.single)==ElectricalLightControlKind.dimmer;

  /// A requested level is a normalized preview value, not lumens or watts.
  static double normalizedLevel(double level)=>level.isFinite?level.clamp(0.0,1.0).toDouble():0.0;

  static Map<String,double> lightLevels(FloorPlan f,Set<String> active,Map<String,double> dimmerLevels) =>
      levelsForPreview(f, validGroups(f), active, dimmerLevels);

  /// Reuse the validated groups from the current preview frame.
  static Map<String,double> levelsForPreview(FloorPlan f, Iterable<ElectricalLightGroup> groups,
      Set<String> active, Map<String,double> dimmerLevels) {
    final levels=<String,double>{};
    for(final g in groups){
      if(!active.contains(g.id))continue;
      final level=isDimmer(f,g)?normalizedLevel(dimmerLevels[g.id]??1):1.0;
      if(level<=0)continue;
      for(final id in g.lightIds){levels[id]=level;}
    }
    return levels;
  }

  /// Initialize mechanism identities only in detached proposal; commit atomically.
  static FloorPlan put(FloorPlan f,ElectricalLightGroup g){
    return _putOnCopy(FloorPlan.fromJson(f.toJson()), g);
  }

  /// Move one load on a detached floor. All other lamps, controller references,
  /// relay identities and physical circuits are retained. Null means disconnect.
  static FloorPlan assignLamp(FloorPlan floor, String lampId,
      ElectricalLightGroup? destination) {
    final lamps = floor.electricalPoints.where((p) => p.id == lampId);
    if (lamps.length != 1 || !isLight(lamps.single)) {
      throw const FormatException('Светильник недоступен.');
    }
    final copy = FloorPlan.fromJson(floor.toJson());
    final owners = copy.lightGroups.where((g) => g.lightIds.contains(lampId)).toList();
    if (owners.length > 1) {
      throw const FormatException('Проверь повторяющиеся связи светильника.');
    }
    final old = owners.firstOrNull;
    final target = copy.lightGroups.where((g) => g.id == destination?.id).toList();
    if (target.length > 1 || (old != null &&
        copy.lightGroups.where((g) => g.id == old.id).length > 1)) {
      throw const FormatException('Повторяющийся идентификатор группы.');
    }
    if (destination != null && target.isNotEmpty) {
      final saved = target.single;
      if (problem(copy, saved) != null ||
          !saved.controllers.first.same(destination.controllers.first)) {
        throw const FormatException('Проверь связь выбранной клавиши.');
      }
      if (old?.id == saved.id) return copy;
    }
    if (old != null) {
      final rest = old.lightIds.where((id) => id != lampId).toList();
      if (rest.isEmpty) {
        copy.lightGroups.remove(old);
      } else {
        copy.lightGroups[copy.lightGroups.indexOf(old)] = old.withLights(rest);
      }
    }
    if (destination == null) return copy;
    final group = target.firstOrNull ?? destination;
    return _putOnCopy(copy, group.withLights([
      if (target.isNotEmpty) ...group.lightIds, lampId,
    ]));
  }

  static FloorPlan _putOnCopy(FloorPlan copy, ElectricalLightGroup g) {
    final matches=copy.lightGroups.where((x)=>x.id==g.id).length;
    if(matches>1)throw const FormatException('Повторяющийся идентификатор группы.');
    final issue=problem(copy,g);
    if(issue!=null)throw FormatException(issue);
    for(final id in g.controllers.map((r)=>r.pointId).toSet()){
      ElectricalMechanismEdit.initialize(copy.electricalPoints.singleWhere((p)=>p.id==id));
    }
    final i=copy.lightGroups.indexWhere((x)=>x.id==g.id);
    final record=ElectricalLightGroup.fromJson(g.toJson());
    if(i<0){copy.lightGroups.add(record);}else{copy.lightGroups[i]=record;}
    return copy;
  }
  static String? editProblem(FloorPlan f,ElectricalPoint next){
    if(f.electricalDesignDraft?.masters.containsKey(next.id)==true &&
      (next.type!=ElectricalPointType.switchPoint || next.modules.length!=1 ||
      options(next).length!=1 || options(next).single.kind!=ElectricalLightControlKind.direct))
      return 'Сначала отключи режим «Мастер» в карточке выключателя.';
    for(final g in f.lightGroups){
      for(final ref in g.controllers.where((r)=>r.pointId==next.id)){
        final oldKind=kindFor(f,ref);
        final newKind=options(next).where((o)=>o.ref.same(ref)).firstOrNull?.kind;
        if(newKind==null||newKind!=oldKind)return 'Механизм связан с группой света. Сначала измени группу.';
      }
      if(g.lightIds.contains(next.id)&&!isLight(next))return 'Светильник связан с группой света.';
    }
    return null;
  }
}

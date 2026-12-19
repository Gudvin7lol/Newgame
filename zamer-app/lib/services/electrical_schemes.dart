import 'dart:convert';
import 'dart:math' as math;

import '../models/models.dart';
import '../models/electrical_design_draft.dart';
import '../models/electrical_network.dart';
import '../models/electrical_route_3d.dart';
import 'electrical_auto_groups.dart';
import 'electrical_design_engine.dart';
import 'electrical_junction_edit_service.dart';
import 'electrical_route_service.dart';

String rating(double? n,[String suffix='']) => n==null ? '—' :
    '${n.toString().replaceFirst(RegExp(r'\.0$'),'').replaceAll('.',',')}$suffix';

/// Record only explicit nameplate values. Never infer protection from cable text.
class PanelPlan {
  PanelPlan(this.floor) : before=jsonEncode(floor.toJson()),
      draft=ElectricalDesignDraft.fromJson((floor.electricalDesignDraft ?? ElectricalDesignDraft()).toJson()),
      names=ElectricalGroupNames(floor) {
    result=ElectricalDesignEngine.calculate(floor,draft);
  }
  final FloorPlan floor;
  final String before;
  final ElectricalDesignDraft draft;
  final ElectricalGroupNames names;
  late final ElectricalDesignResult result;
  List<ElectricalLineProposal> get lines=>result.lines;
  ElectricalSupplyDraft get supply=>draft.settings;
  String title(int i)=>names.line(lines[i],result);
  double? amps(int i) {
    final line=lines[i];
    final w=line.demandWatts;
    if (w==null) return null;
    return w / (supply.powerFactor * (line.threePhase ?
      math.sqrt(3)*supply.lineVoltageV : supply.phaseVoltageV));
  }
  ElectricalLineManualDraft? device(int i) {
    final line=lines[i];
    final m=draft.lineOverrides[line.id];
    final ids=m?.pointIdsSnapshot;
    return ids==null || (ids.length==line.pointIds.length && ids.toSet().containsAll(line.pointIds)) ? m : null;
  }
  bool stale(int i)=>draft.lineOverrides.containsKey(lines[i].id) && device(i)==null;
  String? shared(int i) {
    final m=device(i);
    final id=m?.rcdId?.trim();
    return m?.protection==ElectricalProtection.groupRcd && id!=null && id.isNotEmpty ? id : null;
  }
  Map<String,List<int>> get branches {
    final groups=<String,List<int>>{};
    for (var i=0;i<lines.length;i++) {
      final id=shared(i);
      groups.putIfAbsent(id==null?'line:$i':'rcd:$id',()=>[]).add(i);
    }
    return groups;
  }
  String label(int i) {
    final m=device(i);
    if (m?.breakerAmps==null) return stale(i)?'Проверить':'Не задан';
    return '${m!.curve ?? ""}${rating(m.breakerAmps," А")}';
  }
  static String differential(ElectricalLineManualDraft m)=>[
    if(m.protection==ElectricalProtection.groupRcd) rating(m.rcdRatedAmps,' А'),
    rating(m.rcdLeakageMa,' мА'), if(m.rcdType!=null) 'тип ${m.rcdType}',
  ].join(' · ');
  List<String> problems(int i) {
    final m=device(i);
    if(stale(i)) return ['Состав линии изменился. Параметры отключены.'];
    final id=shared(i);
    return [
      if(m?.breakerAmps==null) 'Не задан автомат',
      if(m?.breakerAmps!=null && (m?.curve==null || m?.poles==null || m?.breakingKa==null))
        'Неполная маркировка автомата',
      if(m==null || m.protection==ElectricalProtection.unknown) 'Дифзащита не указана'
      else if(m.rcdType==null || m.rcdLeakageMa==null ||
          (m.protection==ElectricalProtection.groupRcd && (id==null || m.rcdRatedAmps==null)))
        'Не все параметры дифзащиты указаны',
      if(id!=null && branches['rcd:$id']!.any((j)=>differential(device(j)!)!=differential(m!)))
        'Разные параметры общего УЗО $id',
      if(id!=null && branches['rcd:$id']!.map((j)=>lines[j].phase).toSet().length>1)
        'Разные фазы под $id. Проверь полюсность и распределение.',
      if(lines[i].threePhase && const ['1P','1P+N','2P'].contains(m?.poles))
        'Проверь число полюсов трёхфазной линии',
      if(m?.adjustedAmpacityAmps==null) 'Нет допустимого тока кабеля',
      if(amps(i)==null) 'Нет расчётного тока',
      for(final issue in result.issues)
        if(issue.subjectId==lines[i].id && issue.severity==ElectricalIssueSeverity.error) issue.message,
    ];
  }

  FloorPlan update(int i,ElectricalLineManualDraft? value,{bool updateShared=false}) {
    if(jsonEncode(floor.toJson())!=before) throw const FormatException('План изменился. Открой линию заново.');
    final line=lines[i];
    final old=draft.lineOverrides[line.id];
    final copy=ElectricalDesignDraft.fromJson(draft.toJson());
    if(stale(i)) {
      if(value!=null) throw const FormatException('Изменился состав линии. Сначала сбрось старую привязку.');
      copy.lineOverrides.remove(line.id);
      return FloorPlan.fromJson(floor.toJson())..electricalDesignDraft=copy;
    }
    if(value!=null && value.lineId!=line.id) throw const FormatException('Выбрана другая линия.');
    if(value?.protection==ElectricalProtection.groupRcd) {
      final id=value!.rcdId;
      if(id==null || id.trim().isEmpty || id.trim()!=id) throw const FormatException('Нужно обозначение УЗО.');
      for(final j in branches['rcd:$id'] ?? <int>[]) {
        if(j!=i && differential(device(j)!)!=differential(value)) {
          if(updateShared && shared(i)==id) {
            final sibling=device(j)!;
            copy.lineOverrides[sibling.lineId]=ElectricalLineManualDraft.fromJson({
              ...sibling.toJson(),'rcdType':value.rcdType,
              'rcdRatedAmps':value.rcdRatedAmps,'rcdLeakageMa':value.rcdLeakageMa,
            });
            continue;
          }
          throw FormatException('У $id уже заданы ${differential(device(j)!)}. Выбери другое УЗО или те же параметры.');
        }
      }
    }
    final locks={...?old?.lockedFields}..removeAll(['breaker','protection','rcd','cable']);
    if(value!=null) {
      value.validate();
      if(value.breakerAmps!=null) locks.add('breaker');
      if(value.protection!=ElectricalProtection.unknown) locks.add('protection');
      if(value.rcdId!=null) locks.add('rcd');
      if(value.cableSectionMm2!=null) locks.add('cable');
    }
    final updated=ElectricalLineManualDraft.fromJson({
      ...?value?.toJson(),
      'lineId':line.id, 'phase':old?.phase.name ?? 'unassigned',
      'moduleRow':old?.moduleRow,'moduleIndex':old?.moduleIndex,
      'lockedFields':locks.toList(), 'pointIdsSnapshot':[...line.pointIds]..sort(),
    });
    if(value==null && old?.moduleRow==null && updated.phase==ElectricalPhase.unassigned && locks.isEmpty) {
      copy.lineOverrides.remove(line.id);
    } else {
      copy.lineOverrides[line.id]=updated;
    }
    copy.validate();
    return FloorPlan.fromJson(floor.toJson())..electricalDesignDraft=copy;
  }
}

/// Adds an explicitly chosen radial sketch. No live cable, core or measured path
/// is replaced, and no core function or terminal is inferred from a route.
class JunctionBranch {
  static ElectricalNetwork create(FloorPlan floor, ElectricalNetwork base,
      {required String box,required String panel,required int cores,
      required ElectricalLineProposal line,required String title,required String id}) {
    final draft=ElectricalJunctionEditService.copy(base);
    if (!floor.electricalPoints.any((p)=>p.id==panel && p.type==ElectricalPointType.panel) ||
        line.pointIds.isEmpty || line.pointIds.toSet().length!=line.pointIds.length ||
        line.pointIds.any((v)=>v==box || v==panel || draft.cables.any((c)=>c.fromPointId==v || c.toPointId==v))) {
      throw const FormatException('Проверь щит и занятые точки. Существующие кабели сохранены.');
    }
    ElectricalJunctionEditService.createCircuit(draft,id:id,name:title,kind:
      line.kind==ElectricalConsumerKind.lighting?ElectricalCircuitKind.lighting:ElectricalCircuitKind.power);
    draft.circuits.last.sourcePanelPointId=panel;
    for(final (i,other) in [panel,...line.pointIds].indexed) {
      final key='$id-$i';
      ElectricalJunctionEditService.createCable(floor,draft,id:key,junctionId:box,
        otherPointId:other,circuitId:id,fromBox:i>0,coreCount:cores);
      final cable=draft.cables.last;
      final routeId='path-$key';
      if(draft.routes3d.any((r)=>r.id==routeId)) throw const FormatException('Повтор трассы.');
      final route=ElectricalRouteService.planeCandidate(floor,cable,planeZMm:floor.defaultHeightMm,
        planeMethod:ElectricalInstallationMethod.aboveCeiling,xFirst:true,routeId:routeId,followPoints:true);
      ElectricalRouteService.upsertForCable(floor,draft,key,route);
    }
    ElectricalJunctionEditService.validateForSave(floor,box,draft);
    return draft;
  }
}

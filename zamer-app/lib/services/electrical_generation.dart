import 'dart:convert';
import 'dart:math' as math;
import '../models/models.dart';
import '../models/electrical_design_draft.dart';
import '../models/electrical_network.dart';
import '../models/electrical_route_3d.dart';
import 'electrical_auto_groups.dart';
import 'electrical_design_engine.dart';
import 'electrical_junction_edit_service.dart';
import 'electrical_light_control_service.dart';
import 'electrical_network_service.dart';
import 'electrical_plan_tools.dart';
import 'electrical_room_geometry.dart';
import 'electrical_route_service.dart';
import 'geometry_service.dart';
import 'electrical_panel_catalog.dart';
import 'electrical_din_layout.dart';

typedef _Pin=({String bus,String mark,ElectricalCorePurpose role});

/// One independent board branch. All ids, terminals and labels are stable
/// while toggling preview selections. No edits to the live floor.
class GenerationBranch {
  GenerationBranch(this.number,this.title,this.box,this.isNew,this.network,
      this.controls,this.suggestion,this.length);
  final int number;
  final String title;
  final ElectricalPoint box;
  final bool isNew;
  final ElectricalNetwork network;
  final List<ElectricalLightGroup> controls;
  final ElectricalLightGroup? suggestion;
  final double length;
  String get circuit=>network.circuits.single.id;
  Set<String> get endpoints=>{box.id,for(final c in network.cables) c.toPointId};
  String get caption=>'C$number · $title';
  String terminalText(ElectricalTerminalRecord t) {
    final parts=<String>[];
    for(final ref in t.members){
      final i=network.cables.indexWhere((c)=>c.id==ref.cableId);
      parts.add('K${i+1}.${ref.coreId}');
    }
    return '${t.mark}   ${parts.join("  ·  ")}';
  }
}

class ElectricalGeneration {
  ElectricalGeneration(FloorPlan live,{this.automatic=false,this.onlyLine,this.targetBox,String? sourcePanel}):source=jsonEncode(live.toJson()),
    base=FloorPlan.fromJson(live.toJson()) {
    if(names.points.length!=base.electricalPoints.length) {
      throw const FormatException('Проверь повторяющиеся точки.');
    }
    if(panels.length==1) panel=panels.single.id;
    if(sourcePanel!=null){
      if(!panels.any((p)=>p.id==sourcePanel)) throw const FormatException('Выбери щит.');
      panel=sourcePanel;
    }
    suggest=automatic;
    rebuild();
  }
  final bool automatic;
  List<String> boardReport=const [];
  bool boardChanged=false;
  bool get actionable=>chosen.isNotEmpty || boardChanged;
  final String? onlyLine,targetBox;
  static ElectricalNetwork forBox(FloorPlan floor, ElectricalNetwork draft,
      {required String box,required String sourcePanel,required String line}) {
    final copy=FloorPlan.fromJson(floor.toJson())..electricalNetwork=ElectricalJunctionEditService.copy(draft);
    final g=ElectricalGeneration(copy,onlyLine:line,targetBox:box,sourcePanel:sourcePanel);
    if(g.chosen.length!=1 || g.error!=null) {
      throw FormatException(g.error??g.skipped.lastOrNull??'Проверь группу и связь выключателей.');
    }
    final result=g.preview.electricalNetwork!;
    ElectricalJunctionEditService.validateForSave(floor,box,result);
    return result;
  }
  final String source;
  final FloorPlan base;
  late final names=ElectricalGroupNames(base);
  late final design=ElectricalDesignEngine.calculate(base,base.electricalDesignDraft??ElectricalDesignDraft());
  late final faces=GeometryService.roomFaces(base);
  late final rooms={for(final p in base.electricalPoints)
    p.id:ElectricalRoomGeometry.roomFor(base,p,faces)?.key};
  late final panels=base.electricalPoints.where((p)=>p.type==ElectricalPointType.panel).toList();
  late final valid=ElectricalLightControlService.validGroups(base);
  late FloorPlan preview;
  final branches=<GenerationBranch>[];
  final skipped=<String>[];
  final excluded=<int>{};
  String? panel;
  bool suggest=false;
  bool confirmed=false;
  GenerationBranch? focus;
  String? error;
  Iterable<GenerationBranch> get chosen=>branches.where((b)=>!excluded.contains(b.number));
  bool get ready=>actionable && error==null && confirmed;
  int get cableCount=>chosen.fold(0,(v,b)=>v+b.network.cables.length);
  int get spliceCount=>chosen.fold(0,(v,b)=>v+b.network.terminals.length);
  double get length=>chosen.fold(0.0,(v,b)=>v+b.length);
  Set<String> get highlights=>focus?.endpoints ?? {for(final b in chosen)b.box.id};

  static String snapshot(FloorPlan floor,Iterable<String> loads) {
    final ids=loads.toList()..sort();
    return jsonEncode([ids,for(final g in floor.lightGroups.where((g)=>g.lightIds.any(ids.contains)))
      [g.id,g.lightIds,g.relayId,for(final r in g.controllers)
        [r.pointId,r.mechanismId,r.channel,ElectricalLightControlService.kindFor(floor,r)?.name]]]);
  }
  static List<String> stale(FloorPlan floor,ElectricalDesignResult design,{Set<String>? filter}) {
    final lines={for(final l in design.lines)l.id:l};
    return [for(final c in floor.electricalNetwork?.circuits ?? <ElectricalCircuitRecord>[])
      if((filter==null || filter.contains(c.id)) && c.generatedSnapshot!=null && (!lines.containsKey(c.generatedLineId) ||
          c.generatedSnapshot!=snapshot(floor,lines[c.generatedLineId]!.pointIds)))
        '${c.name} · изменился состав или управление. Сверь клеммы коробки.'];
  }

  void hit(String? point,math.Point<double> mm,double radius) {
    if(point!=null && panels.any((p)=>p.id==point)) {
      if(panel!=point){panel=point;rebuild();}
      return;
    }
    final hit=chosen.where((b)=>b.endpoints.contains(point) ||
        math.Point(b.box.xMm,b.box.yMm).distanceTo(mm)<radius).firstOrNull;
    focus=focus==hit?null:hit;
  }

  void toggle(GenerationBranch b) {
    if(!excluded.add(b.number)) excluded.remove(b.number);
    focus=excluded.contains(b.number)?null:b;
    compose();
  }
  void compose() {
    confirmed=false;
    error=null;
    preview=FloorPlan.fromJson(base.toJson());
    final net=preview.electricalNetwork??=ElectricalNetwork();
    for(final b in chosen) {
      if(b.isNew)preview.electricalPoints.add(ElectricalPoint.fromJson(b.box.toJson()));
      if(b.suggestion!=null)preview.lightGroups.add(b.suggestion!);
      net.circuits.addAll(b.network.circuits);
      net.cables.addAll(b.network.cables);
      net.routes3d.addAll(b.network.routes3d);
      net.terminals.addAll(b.network.terminals);
    }
    error=ElectricalNetworkService.inspect(preview)
        .where((i)=>i.severity==ElectricalNetworkSeverity.error).firstOrNull?.message;
    boardChanged=false;
    boardReport=const [];
    if(automatic && panel!=null && error==null){
      try{
        final layout=ElectricalDinLayout(preview);
        if(layout.lines.isEmpty)return;
        final e=PanelEditor(layout);
        final report=e.fillMissing();
        if(!layout.complete){
          boardReport=['Щит сохранён без изменений. Проверь места и резерв.',...layout.headIssues,...layout.issues.values];
          return;
        }
        final next=layout.apply();
        boardChanged=jsonEncode(next.toJson())!=jsonEncode(preview.electricalDesignDraft?.toJson());
        if(boardChanged)preview.electricalDesignDraft=next;
        boardReport=['Щит · ${layout.rows} реек · занято ${layout.used} из ${layout.capacity}',...report];
      }on FormatException catch(e){boardReport=[e.message];}
    }
  }
  FloorPlan apply(FloorPlan live) {
    if(source!=jsonEncode(live.toJson()))throw const FormatException('План изменился. Открой предпросмотр заново.');
    if(!ready)throw FormatException(error??'Подтверди выбранные схемы.');
    return FloorPlan.fromJson(preview.toJson());
  }

  void rebuild(){
    branches.clear();
    skipped.clear();
    focus=null;
    final work=FloorPlan.fromJson(base.toJson());
    final net=work.electricalNetwork??ElectricalNetwork();
    final weak=net.circuits.where((c)=>c.kind==ElectricalCircuitKind.lowVoltage).map((c)=>c.id).toSet();
    final busy=<String>{
      for(final c in net.cables)if(!weak.contains(c.circuitId))...[c.fromPointId,c.toPointId]
        else ...[c.fromPointId,c.toPointId].where((id)=>work.electricalPoints.any((p)=>p.id==id && p.type==ElectricalPointType.junctionBox)),
      for(final r in work.electricalRuns)...[r.startPointId,r.endPointId],
      for(final t in net.terminals)t.junctionPointId,
    };
    final taken={for(final c in net.circuits)c.id,for(final c in net.cables)c.id,
      for(final t in net.terminals)t.id,for(final r in net.routes3d)r.id};
    var serial=0;
    String fresh(){
      while(true){
        final key='plan31-${++serial}';
        if(!taken.any((v)=>v==key || v.startsWith('$key-'))){taken.add(key);return key;}
      }
    }
    skipped.addAll(stale(base,design));
    for(final issue in design.issues.where((e)=>e.code=='MISSING_CONSUMER_CLASS')) {
      skipped.add('${names.points[issue.subjectId]?.label ?? "Точка"} · задай тип нагрузки');
    }
    if(panel==null){
      skipped.add(panels.isEmpty?'Добавь щит на плане.':'Нажми нужный щит на плане.');
      compose();return;
    }
    for(final (i,line) in design.lines.indexed) {
      if(onlyLine!=null && line.id!=onlyLine) continue;
      final title=names.line(line,design);
      final ids=line.pointIds.toSet();
      final light=line.kind==ElectricalConsumerKind.lighting;
      try {
        if(ids.any(busy.contains) || net.circuits.any((c)=>c.generatedLineId==line.id)){
          throw const FormatException('уже есть трасса или ручная линия');
        }
        if(line.threePhase || line.critical || (line.kind!=ElectricalConsumerKind.sockets && !light) ||
           line.pointIds.any((id)=>design.consumers[id]!.isDedicated)) {
          throw const FormatException('отдельная линия, задай вручную');
        }
        if(design.issues.any((e)=>e.severity==ElectricalIssueSeverity.error && e.subjectId==line.id)){
          throw const FormatException('проверь замечания щита');
        }
        final room=rooms[line.pointIds.first];
        if(room==null || ids.any((id)=>rooms[id]!=room)) {
          throw const FormatException('не определена одна комната');
        }
        final controls=<ElectricalLightGroup>[];
        ElectricalLightGroup? proposal;
        if(light) {
          controls.addAll(valid.where((g)=>g.lightIds.any(ids.contains)));
          if(controls.isEmpty && suggest && !base.lightGroups.any((g)=>g.lightIds.any(ids.contains))) {
            final free=work.electricalPoints.where((p)=>rooms[p.id]==room &&
              !busy.contains(p.id) && PlanTools.canPair(work,p) &&
              ElectricalLightControlService.options(p).single.kind==ElectricalLightControlKind.direct).toList();
            if(free.length==1){
              final k=ElectricalLightControlService.options(free.single).single;
              var n=i+1;
              while(work.lightGroups.any((g)=>g.id=='plan31-light-$n')) {n++;}
              proposal=ElectricalLightGroup(id:'plan31-light-$n',name:title,pointId:k.pointId,
                mechanismId:k.mechanismId,channel:k.channel,lightIds:line.pointIds);
              if(ElectricalLightControlService.problem(work,proposal)!=null) {
                throw const FormatException('проверь связь света');
              }
              controls.add(proposal);
            }
          }
          if(!controls.expand((g)=>g.lightIds).toSet().containsAll(ids)) {
            throw const FormatException('назначь выключатель всем лампам группы');
          }
          for(final g in controls) {
            if(!ids.containsAll(g.lightIds) || g.relayId!=null) {
              throw const FormatException('реле или несколько групп щита');
            }
            for(final r in g.controllers) {
              final kind=ElectricalLightControlService.kindFor(work,r);
              if(!const {ElectricalLightControlKind.direct,ElectricalLightControlKind.twoWay,
                ElectricalLightControlKind.intermediate}.contains(kind)) {
                throw const FormatException('особый механизм, задай вручную');
              }
              if(busy.contains(r.pointId) || design.consumers.containsKey(r.pointId) ||
                base.lightGroups.any((v)=>v.usesPoint(r.pointId) && !controls.contains(v))) {
                throw const FormatException('общий или занятый выключатель');
              }
            }
          }
        } else if(ids.any((id)=>!const {ElectricalPointType.socket,ElectricalPointType.frame}
            .contains(names.points[id]!.type))) {
          throw const FormatException('проверь тип розетки');
        }
        final options=work.electricalPoints.where((p)=>p.type==ElectricalPointType.junctionBox &&
            rooms[p.id]==room && !busy.contains(p.id)).toList();
        final ends={...ids,if(automatic)panel!,if(automatic)for(final g in controls)for(final r in g.controllers)r.pointId};
        double distance(ElectricalPoint p)=>ends.fold(0.0,(v,id){
          final q=names.points[id]!;
          return v+(p.xMm-q.xMm).abs()+(p.yMm-q.yMm).abs();
        });
        options.sort((a,b)=>distance(a).compareTo(distance(b)));
        final box=targetBox==null ? options.firstOrNull ?? PlanTools.boxes(work,targets:ids,optimiseFor:automatic?ends:null).firstOrNull :
          work.electricalPoints.where((p)=>p.type==ElectricalPointType.junctionBox && p.id==targetBox).firstOrNull;
        final create=targetBox==null && options.isEmpty;
        if(box==null)throw const FormatException('нет свободного места для коробки');
        final draft=FloorPlan.fromJson(work.toJson());
        if(create)draft.electricalPoints.add(box);
        if(proposal!=null)draft.lightGroups.add(proposal);
        final branch=_branch(draft,i+1,title,fresh(),line,box,create,controls,proposal);
        branches.add(branch);
        busy.addAll(branch.endpoints);
        if(create)work.electricalPoints.add(box);
        if(proposal!=null)work.lightGroups.add(proposal);
      } on FormatException catch(e) { skipped.add('C${i+1} · $title — ${e.message}'); }
    }
    compose();
  }

  GenerationBranch _branch(FloorPlan f,int number,String title,String id,ElectricalLineProposal line,
      ElectricalPoint box,bool isNew,List<ElectricalLightGroup> controls,ElectricalLightGroup? suggestion) {
    final group=ElectricalNetwork();
    final light=controls.isNotEmpty;
    group.circuits.add(ElectricalCircuitRecord(id:id,name:title,sourcePanelPointId:panel,
      kind:light?ElectricalCircuitKind.lighting:ElectricalCircuitKind.power,
      generatedLineId:line.id,generatedSnapshot:snapshot(f,line.pointIds)));
    final pins=<String,List<_Pin>>{};
    void pin(String point,String bus,ElectricalCorePurpose role,[String? mark]){
      pins.putIfAbsent(point,()=>[]).add((bus:bus,role:role,mark:mark??bus));
    }
    void power(String p,String live){
      pin(p,live,live=='L'?ElectricalCorePurpose.phase:ElectricalCorePurpose.switchedPhase);
      pin(p,'N',ElectricalCorePurpose.neutral);
      pin(p,'PE',ElectricalCorePurpose.protectiveEarth);
    }
    power(panel!,'L');
    if(!light) {
      for(final p in line.pointIds) {power(p,'L');}
    } else {
      for(final (i,g) in controls.indexed) {
        final output='L′${i+1}';
        for(final p in g.lightIds) {power(p,output);}
        final keys=g.controllers;
        for(final (j,r) in keys.indexed) {
          void wire(String bus)=>pin(r.pointId,bus,bus=='L'?
              ElectricalCorePurpose.phase:ElectricalCorePurpose.switchedPhase,'Кл. ${r.channel} · $bus');
          if(j==0)wire('L');
          if(j>0) {for(final pair in ['A','B']) {wire('T${i+1}.$j$pair');}}
          if(j<keys.length-1) {for(final pair in ['A','B']) {wire('T${i+1}.${j+1}$pair');}}
          if(j==keys.length-1)wire(output);
        }
      }
      for(final p in controls.expand((g)=>g.controllers).map((r)=>r.pointId).toSet()) {
        pin(p,'PE',ElectricalCorePurpose.protectiveEarth);
      }
    }
    var length=0.0;
    final buses=<String,List<ElectricalCoreReference>>{};
    for(final (index,entry) in pins.entries.indexed) {
      final p=entry.key;
      final key='$id-c$index';
      ElectricalJunctionEditService.createCable(f,group,id:key,junctionId:box.id,otherPointId:p,
        circuitId:id,fromBox:p!=panel,coreCount:entry.value.length,
        description:'C$number · ${names.point(p)}');
      final cable=group.cables.last;
      if(p==panel || line.pointIds.contains(p)){
        final section=base.electricalDesignDraft?.lineOverrides[line.id]?.cableSectionMm2;
        if(section==null) cable.cableSpec=light?PlanCables.light:PlanCables.socket;
        else {cable.cableSpec='3×${section.toString().replaceFirst(RegExp(r"\.0$"),"").replaceAll(".",",")} мм²';}
      }
      for(final (j,v) in entry.value.indexed) {
        final core=cable.cores[j]..purpose=v.role..mark=v.mark;
        buses.putIfAbsent(v.bus,()=>[]).add(ElectricalCoreReference(cableId:key,coreId:core.id));
      }
      final path=ElectricalRouteService.planeCandidate(f,cable,planeZMm:f.defaultHeightMm,
        planeMethod:ElectricalInstallationMethod.aboveCeiling,xFirst:true,routeId:'$id-p$index',followPoints:true);
      ElectricalRouteService.upsertForCable(f,group,key,path);
      length+=ElectricalRouteService.measure(f,path).geometricMm;
    }
    for(final (i,bus) in buses.entries.indexed) {
      ElectricalJunctionEditService.createTerminal(f,group,id:'$id-t$i',junctionId:box.id,
        mark:'X${i+1} · ${bus.key}',members:bus.value);
    }
    return GenerationBranch(number,title,box,isNew,group,controls,suggestion,length);
  }
}

import 'dart:convert';
import 'dart:math' as math;
import '../models/models.dart';
import '../models/electrical_design_draft.dart';
import '../models/electrical_network.dart';
import 'electrical_route_service.dart';
import 'electrical_trace.dart';
import 'electrical_generation.dart';
import 'electrical_schemes.dart';

typedef JobStep=({String token,String title,String body,String? cable,String? box,Set<String> points,bool valid});
typedef JobItem=({String name,String unit,double qty,bool work});
class ElectricalJob {
  ElectricalJob(FloorPlan live):floor=FloorPlan.fromJson(live.toJson()){
    design=floor.electricalDesignDraft??=ElectricalDesignDraft();
    rebuild();
  }
  final FloorPlan floor;
  late final ElectricalDesignDraft design;
  final steps=<JobStep>[];
  final items=<String,JobItem>{};
  final notes=<String>[];
  final boxes=<String,String>{};
  int at=0,tab=0;
  bool dirty=false;
  int get completed=>steps.where((s)=>s.valid&&design.installed.contains(s.token)).length;
  JobStep? get current=>tab!=0||steps.isEmpty?null:steps[at];
  double sum(bool work)=>items.entries.where((e)=>e.value.work==work).fold<double>(0,(v,e)=>v+e.value.qty*(design.electricalPrices[e.key]??0));
  int get unpriced=>items.keys.where((k)=>(design.electricalPrices[k]??0)<=0).length;
  String name(String id){
    final p=floor.electricalPoints.where((p)=>p.id==id).firstOrNull;
    return boxes[id]??(p==null?'Нет точки $id':p.label.trim().isEmpty?p.type.label:p.label);
  }
  void add(String name,{String unit='шт.',double qty=1,bool work=false}){
    if(qty<=0||!qty.isFinite)return;
    final k='$name|$unit';
    items[k]=(name:name,unit:unit,qty:(items[k]?.qty??0)+qty,work:work);
  }
  void mark(bool checked){
    final s=current;
    if(s==null||!s.valid)return;
    dirty=true;
    if(checked){design.installed.add(s.token);}else{design.installed.remove(s.token);}
  }
  void select(String id){
    for(var k=1;k<=steps.length;k++){
      final next=(at+k)%steps.length;
      if(steps[next].points.contains(id)){tab=0;at=next;return;}
    }
  }
  void rebuild(){
    steps.clear();items.clear();notes.clear();boxes.clear();
    final net=floor.electricalNetwork??ElectricalNetwork();
    final panel=PanelPlan(floor);
    notes.addAll(ElectricalGeneration.stale(floor,panel.result));
    final stale={for(final c in net.circuits)if(c.generatedSnapshot!=null &&
        ElectricalGeneration.stale(floor,panel.result,filter:{c.id}).isNotEmpty)c.id};
    for(final id in design.masters.keys){
      notes.add('Мастер · ${name(id)}. Нужна проверка управления светом. Контактор или реле и защита управления в смету автоматически не включены.');
    }
    if(floor.electricalRuns.isNotEmpty)notes.add('Черновые линии не входят в метраж. Учтены только физические трассы.');
    for(final p in floor.electricalPoints){
      if(p.type==ElectricalPointType.junctionBox){
        boxes[p.id]='РК-${boxes.length+1}';
        add('Коробка распределительная');
      }else if(const {ElectricalPointType.frame,ElectricalPointType.socket,ElectricalPointType.tvSocket,
        ElectricalPointType.dataSocket,ElectricalPointType.switchPoint}.contains(p.type)){
        for(final m in p.modules){add('Механизм · ${m.label}');}
        if(p.modules.isNotEmpty)add('Рамка · постов ${p.modules.length}');
        add('Подрозетник',qty:p.modules.where((m)=>m!=ElectricalModuleType.blank).length.toDouble());
      }else if(p.type==ElectricalPointType.wallLight||p.type==ElectricalPointType.ceilingLight){
        add(p.type.label);
      }else if(p.type==ElectricalPointType.panel){add('Корпус щита');}
    }
    for(final (i,l) in panel.lines.indexed){
      final d=panel.device(i);
      if(d?.breakerAmps==null){notes.add('C${i+1} · номинал не задан');continue;}
      add('${d!.protection==ElectricalProtection.rcbo?"Дифавтомат":"Автомат"} · ${panel.label(i)}');
    }
    for(final b in panel.branches.values){
      if(panel.shared(b.first)!=null)add('УЗО · ${PanelPlan.differential(panel.device(b.first)!)}');
    }
    if(panel.supply.inputBreakerAmps!=null)add('Вводной автомат · ${rating(panel.supply.inputBreakerAmps," А")}');
    add('Монтаж электроточек',qty:floor.electricalPoints.length.toDouble(),work:true);
    final ids={for(final (i,c) in net.cables.indexed)c.id:'К${i+1}'};
    final valid=<String>{};
    final signatures=<String,String>{};
    for(final c in net.cables){
      final path=net.routes3d.where((r)=>r.id==c.route3dId).firstOrNull;
      final spec=c.cableSpec?.trim();
      final label=spec==null||spec.isEmpty?'Уточнить марку · ${c.cores.length} жил':spec;
      if(spec==null||spec.isEmpty)notes.add('${ids[c.id]} · марка не указана');
      final parts=<String>[label];
      try{
        final m=ElectricalRouteService.measureCable(floor,c);
        final length=m.geometricMm/1000;
        final total=length+(m.reserveMm==null?length*design.reservePercent/100:m.reserveMm!/1000);
        add('Кабель · $label',unit:'м',qty:total);
        add('Прокладка кабеля',unit:'м',qty:length,work:true);
        parts.add('${length.toStringAsFixed(2)} м · с запасом ${total.toStringAsFixed(2)} м');
        final vs=path!.vertices;
        for(var j=1;j<vs.length;j++){
          final a=vs[j-1],b=vs[j],edge=CableTrace.wallFace(floor,a,b);
          final mid=math.Point((a.xMm+b.xMm)/2,(a.yMm+b.yMm)/2);
          parts.add('$j. ${CableTrace.leg(a,b)}${edge==null?"":" · от стены ${edge.distanceTo(mid).round()} мм"}');
        }
        if(!stale.contains(c.circuitId)){valid.add(c.id);}else{parts.add('Схема изменилась. Проверь группу.');}
      }on FormatException catch(e){parts.add(e.message);notes.add('${ids[c.id]} · нет проверенной длины');}
      final sig=jsonEncode([c.toJson(),path?.toJson()]);
      signatures[c.id]=sig;
      steps.add((token:sig,title:'${ids[c.id]} · ${name(c.fromPointId)} → ${name(c.toPointId)}',
        body:parts.join('\n'),cable:c.id,box:null,points:{c.fromPointId,c.toPointId},valid:valid.contains(c.id)));
    }
    for(final (i,t) in net.terminals.indexed){
      final ends=<String>[];
      var ok=boxes.containsKey(t.junctionPointId)&&t.members.length>=2;
      for(final r in t.members){
        final c=net.cables.where((e)=>e.id==r.cableId).firstOrNull;
        final core=c?.cores.where((e)=>e.id==r.coreId).firstOrNull;
        if(!valid.contains(r.cableId)||core==null)ok=false;
        final other=c==null?'?':name(c.fromPointId==t.junctionPointId?c.toPointId:c.fromPointId);
        ends.add('${ids[r.cableId]??"?"} · жила ${r.coreId} · $other · ${core?.mark??"?"}');
      }
      add('Клемма · жил ${t.members.length}');
      add('Соединение жил',work:true);
      steps.add((token:jsonEncode([t.toJson(),for(final r in t.members)signatures[r.cableId]]),
        title:'${name(t.junctionPointId)} · ${t.mark.isEmpty?"X${i+1}":t.mark}',
        body:ends.join('\n'),cable:null,box:t.junctionPointId,points:{t.junctionPointId},valid:ok));
    }
  }
  FloorPlan apply(){
    design.installed.retainAll(steps.where((s)=>s.valid).map((s)=>s.token).toSet());
    design.validate();
    return FloorPlan.fromJson(floor.toJson());
  }
}

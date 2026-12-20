import 'package:flutter/material.dart';
import '../services/electrical_din_layout.dart';
import '../services/electrical_schemes.dart';
import '../services/electrical_p36.dart';
import '../models/electrical_network.dart';
import '../models/electrical_design_draft.dart';
import 'electrical_pictorial.dart';

const _gold=Color(0xffffcc96),_mint=Color(0xff95dfcb);
const _small=TextStyle(fontSize:12,height:1.35,color:Color(0xffcdc6bd));
const _bold=TextStyle(fontSize:14,fontWeight:FontWeight.w700);
Duration _motion(BuildContext context)=>MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:210);

class CabinetView extends StatefulWidget {
  const CabinetView(this.plan,this.layout,{super.key,required this.open,required this.supply});
  final PanelPlan plan;
  final ElectricalDinLayout layout;
  final ValueChanged<int> open;
  final VoidCallback supply;
  @override
  State<CabinetView> createState()=>_CabinetState();
}
class _CabinetState extends State<CabinetView>{
  int? selected;
  final widths=<String,int>{};
  @override
  Widget build(BuildContext context){
    final p=widget.plan,d=widget.layout;
    final masters=p.floor.electricalPoints.where((e)=>p.floor.electricalDesignDraft?.masters.containsKey(e.id)==true).toList();
    final grid=d.slots.map((r)=>r.toList()).toList();
    final cards=<Widget>[];
    final claims=<String,int>{};
    final loads=[for(final m in masters) p.floor.lightGroups.where((g)=>MasterLight.targets(p.floor,m.id).contains(g.id)).expand((g)=>g.lightIds).toSet()];
    for(final lamps in loads){
      for(final id in lamps){claims[id]=(claims[id]??0)+1;}
    }
    for(final (n,m) in masters.indexed){
      final lamps=loads[n];
      final affected=[for(final (i,l) in p.lines.indexed)if(l.pointIds.any(lamps.contains))i];
      final partial=affected.where((i)=>!p.lines[i].pointIds.every(lamps.contains)).toList();
      final unmapped=lamps.difference(affected.expand((i)=>p.lines[i].pointIds).toSet());
      final width=widths[m.id]??0;
      final reason=lamps.isEmpty?'Сначала выбери светильники.':unmapped.isNotEmpty?'Есть светильники без линии.':
        partial.isNotEmpty?'Выбрана часть линии ${partial.map((i)=>"C${i+1}").join(", ")}. Проверь разделение групп.':
        lamps.any((id)=>claims[id]!>1)?'Есть общий свет с другим мастером. Проверь логику.':null;
      DinPlace? pos;
      if(reason==null&&width>0){
        for(final (r,row) in grid.indexed){
          for(int c=0;c+width<=row.length;c++){
            if(row.getRange(c,c+width).every((e)=>e==null)){
              row.fillRange(c,c+width,-10000-n);
              pos=(row:r,slot:c);
              break;
            }
          }
          if(pos!=null)break;
        }
      }
      cards.add(Container(margin:const EdgeInsets.only(top:10),padding:const EdgeInsets.all(12),
        decoration:BoxDecoration(color:const Color(0xff2e2a26),borderRadius:BorderRadius.circular(16)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('Мастер · ${p.names.point(m.id)}',style:_bold),
          const SizedBox(height:8),
          Row(children:[
            const Icon(Icons.power_settings_new,color:_gold),const Icon(Icons.arrow_forward_rounded,size:18),
            Expanded(child:Text('KM${n+1} · контактор?',style:const TextStyle(color:_gold,fontWeight:FontWeight.bold))),
            const Icon(Icons.arrow_forward_rounded,size:18),const Icon(Icons.lightbulb_outline,color:_mint),Text(' × ${lamps.length}'),
          ]),
          Wrap(spacing:6,children:[for(final i in affected)ActionChip(
            label:Text('C${i+1} · ${p.title(i)}',overflow:TextOverflow.ellipsis),onPressed:()=>widget.open(i))]),
          if(reason!=null)Text(reason,style:_small.copyWith(color:_gold)) else ...[
            const Text('Примерить ширину на рейке',style:_small),
            Wrap(spacing:5,children:[for(final w in [1,2,3,4])ChoiceChip(key:ValueKey('km-${m.id}-$w'),
              showCheckmark:false,selected:width==w,label:Text('$w М'),
              onSelected:(on)=>setState(()=>widths[m.id]=on?w:0))]),
            if(width>0)Text(pos==null?'Нет смежных мест': 'KM${n+1} · рейка ${pos.row+1} · место ${pos.slot+1} · $width М',
              key:ValueKey('fit-${m.id}'),style:_small.copyWith(color:pos==null?_gold:_mint)),
          ],
          const Text('Эскиз управления. Модель и защита цепи управления не выбраны. Примерка не меняет проект и смету.',style:_small),
        ])));
    }
    final id=selected;
    final current=id!=null&&grid.any((row)=>row.contains(id))?id:null;
    String code(int i)=>i<=-10000?'KM${-9999-i}':i>=0?'C${i+1}':d.heads[-3-i].line==null?'Ввод':d.heads[-3-i].name;
    final head=current!=null&&current<0&&current>-10000?d.heads[-3-current]:null;
    final related=[for(final (i,l) in p.lines.indexed)if(i==current||head!=null&&(head.line==null||p.shared(i)==head.name))i];
    final remaining=grid.expand((r)=>r).where((e)=>e==null).length;
    Widget rowView(int r,List<int?> row){
      final items=<Widget>[];
      for(int c=0;c<row.length;){
        final i=row[c];
        final start=c++;
        if(i!=null&&i!=-1){while(c<row.length&&row[c]==i){c++;}}
        final w=c-start;
        final name=i==null?'—':i==-1?'Рез.':code(i);
        final dim=i==null||i==-1;
        final km=i!=null&&i<=-10000;
        final mark=dim||km?'':i!<0?rating(d.heads[-3-i].amps,' А'):p.label(i);
        final diff=!dim&&!km&&(i!<0?d.heads[-3-i].line!=null:p.device(i)?.protection==ElectricalProtection.rcbo);
        final active=!dim&&(i==current||related.contains(i));
        items.add(Semantics(button:!dim,label:'Рейка ${r+1}, место ${start+1}, $name',child:GestureDetector(
          key:ValueKey('cab-$r-$start'),onTap:dim?null:()=>setState(()=>selected=i==current?null:i),
          child:AnimatedContainer(duration:_motion(context),width:54.0*w,margin:EdgeInsets.zero,
            decoration:BoxDecoration(borderRadius:BorderRadius.circular(8),border:Border.all(color:active?_gold:km?_mint:Colors.white12),
              color:active?const Color(0xff564334):const Color(0xff262627)),
            padding:const EdgeInsets.all(3),child:Column(children:[
              Text(w==1?'${start+1}':'${start+1}–${start+w}',style:_small),
              SizedBox(height:75,child:Center(child:dim?const Icon(Icons.more_horiz,color:Colors.white24):
                km?const Icon(Icons.electrical_services,size:32,color:_mint):ModuleFace(differential:diff,
                  missing:mark=='—'||mark=='Не задан'||mark=='Проверить',mark:mark=='Не задан'?'?':mark))),
              FittedBox(fit:BoxFit.scaleDown,child:Text(name,style:_bold.copyWith(color:active?_gold:km?_mint:Colors.white))),
            ])))));
      }
      return Padding(padding:const EdgeInsets.symmetric(vertical:6),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text('Рейка ${r+1}   ·   ${row.length} М',style:_small),
        const SizedBox(height:4),
        SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:items)),
      ]));
    }
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text('Свободно $remaining из ${d.capacity} М   ·   Резерв ${d.cabinet.reserved} М',style:_bold),
      if((remaining+d.cabinet.reserved)*100<d.capacity*d.cabinet.reservePercent)
        const Text('Запас меньше заданного',style:TextStyle(color:_gold)),
      const Text('Листай рейку в сторону. Нажми аппарат, чтобы увидеть его группы.',style:_small),
      for(final (r,row) in grid.indexed)rowView(r,row),
      if(current!=null)AnimatedSize(duration:_motion(context),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(current<=-10000)Text('${code(current)} · примерка для ${p.names.point(masters[-10000-current].id)}',style:_bold)
        else ...[
          Text(head==null?'${code(current)} · ${p.label(current)}':head.line==null?'Вводной автомат':'УЗО · ${head.name}',style:_bold),
          if(head!=null&&head.line==null)TextButton(onPressed:widget.supply,child:const Text('Настроить ввод')),
          for(final i in related)ListTile(key:ValueKey('cab-line-$i'),dense:true,contentPadding:EdgeInsets.zero,
            title:Text('C${i+1} · ${p.title(i)}'),trailing:const Icon(Icons.chevron_right),onTap:()=>widget.open(i)),
        ],
      ])),
      if(p.supply.inputBreakerAmps==null)Align(alignment:Alignment.centerLeft,child:TextButton.icon(
        onPressed:widget.supply,icon:const Icon(Icons.add),label:const Text('Задать вводной автомат'))),
      for(final issue in d.headIssues)Text(issue,style:const TextStyle(color:_gold)),
      for(final e in d.issues.entries)Text('C${e.key+1} · ${e.value}',style:const TextStyle(color:_gold)),
      ...cards,
    ]);
  }
}

class TravellerView extends StatelessWidget{
  const TravellerView({super.key,required this.cables,required this.terms,required this.label,required this.open});
  final List<ElectricalCableRecord> cables;
  final List<ElectricalTerminalRecord> terms;
  final String Function(ElectricalCableRecord) label;
  final ValueChanged<String> open;
  @override
  Widget build(BuildContext context){
    final byId={for(final c in cables)c.id:c};
    final pattern=RegExp(r'· T(\d+)\.(\d+)([AB])$');
    final pairs=<({String circuit,String group,int step}),Map<String,ElectricalTerminalRecord>>{};
    final ends=<String,Set<String>>{};
    final nodes=<String,String>{};
    var incomplete=false;
    for(final t in terms){
      final match=pattern.firstMatch(t.mark);
      if(match==null)continue;
      final bus=t.mark.split('· ').last;
      final ids=<String>{};
      for(final ref in t.members){
        final c=byId[ref.cableId];
        final w=c?.cores.where((e)=>e.id==ref.coreId).firstOrNull;
        if(c==null||w==null||w.purpose!=ElectricalCorePurpose.switchedPhase||!w.mark.endsWith('· $bus'))continue;
        final node='${c.id}/${w.mark.split("·").first.trim()}';
        nodes[node]='${label(c)} · ${w.mark.split("·").first.trim()}';
        ids.add(node);
      }
      if(ids.length!=2||t.members.length!=2||t.members.map((r)=>r.cableId).toSet().length!=2||
        t.members.map((r)=>byId[r.cableId]?.circuitId).toSet().length!=1){incomplete=true;continue;}
      final key=(circuit:byId[t.members.first.cableId]!.circuitId,group:match[1]!,step:int.parse(match[2]!));
      final pair=pairs.putIfAbsent(key,()=>{});
      if(pair.containsKey(match[3]!)){incomplete=true;pair['duplicate']=t;}
      pair[match[3]!]=t;
      ends[t.id]=ids;
    }
    final keys=pairs.keys.toList()..sort((a,b){
      final cmp=a.circuit.compareTo(b.circuit);
      if(cmp!=0)return cmp;
      return a.group==b.group?a.step.compareTo(b.step):a.group.compareTo(b.group);
    });
    final cards=<Widget>[];
    for(final k in keys){
      final pair=pairs[k]!,a=pair['A'],b=pair['B'];
      if(a==null||b==null||pair.length!=2||!ends[a.id]!.containsAll(ends[b.id]!)){incomplete=true;continue;}
      final from=ends[a.id]!.first,to=ends[a.id]!.last;
      cards.add(Container(margin:const EdgeInsets.only(top:6),padding:const EdgeInsets.all(10),
        decoration:BoxDecoration(color:const Color(0xff302e2c),borderRadius:BorderRadius.circular(14)),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('Цепь T${k.group}   /   участок ${k.step}',style:_small),
          Text(nodes[from]!,style:_bold),
          Row(children:[for(final side in ['A','B'])Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:3),
            child:OutlinedButton(key:ValueKey('pair-${pair[side]!.id}'),style:OutlinedButton.styleFrom(
              foregroundColor:side=='A'?_gold:_mint,padding:const EdgeInsets.symmetric(horizontal:4)),
              onPressed:()=>open(pair[side]!.id),child:FittedBox(fit:BoxFit.scaleDown,
                child:Text('↕ $side · ${pair[side]!.mark.split("·").first.trim()}')))))]),
          Text(nodes[to]!,style:_bold),
        ])));
    }
    if(cards.isEmpty&&!incomplete)return const SizedBox.shrink();
    return Material(type:MaterialType.transparency,child:ExpansionTile(key:const ValueKey('traveller-view'),tilePadding:EdgeInsets.zero,
      childrenPadding:const EdgeInsets.only(bottom:8),expandedCrossAxisAlignment:CrossAxisAlignment.stretch,
      title:const Text('Проходные выключатели',style:_bold),
      subtitle:Text(incomplete?'Проверь пары жил A и B':'Участков · ${cards.length}   /   Выбери A или B',style:_small),
      children:[...cards,if(incomplete)const Text('Неполная или неоднозначная пара. Проверь жилы и клеммы.',style:TextStyle(color:_gold))]));
  }
}

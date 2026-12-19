import 'package:flutter/material.dart';
import '../models/models.dart';
import '../models/electrical_design_draft.dart';
import '../services/electrical_auto_groups.dart';
import '../services/electrical_schemes.dart';
import '../services/electrical_din_layout.dart';
import '../design_system/zamer_tokens.dart';

const _peach = Color(0xffffce9e), _mint = Color(0xff97d8c0);
const _muted = TextStyle(fontSize:12,color:Color(0xffcdc3b9),height:1.35);
const _duration = Duration(milliseconds:220);

/// Filters keep original indices so C numbers agree with the diagram and DIN.
class CircuitDirectory extends StatefulWidget {
  const CircuitDirectory({super.key,required this.data,required this.locate,
    required this.load,required this.device,required this.phase,this.din});
  final PanelPlan data;
  final ElectricalDinLayout? din;
  final void Function(int,String) locate;
  final ValueChanged<ElectricalPoint> load;
  final ValueChanged<int> device,phase;
  @override
  State<CircuitDirectory> createState()=>_DirectoryState();
}

class _DirectoryState extends State<CircuitDirectory>{
  String? expanded;
  int filter=0;
  bool search=false;
  String query='';
  PanelPlan get plan=>widget.data;
  bool get board=>widget.din!=null;
  String get prefix=>board?'board':'load';
  @override
  Widget build(BuildContext context){
    final lines=plan.lines;
    final totals=[for(final line in lines) ElectricalGroupTotals(plan.result,line)];
    final issues=<int,List<String>>{
      for(final (i,_) in lines.indexed)
        i:board?plan.problems(i):[
          if(totals[i].missing.isNotEmpty)'Не хватает исходных данных',
          if(totals[i].estimates>0)'Мощность оценочная',
        ],
    };
    bool accept(int i){
      final kind=lines[i].kind;
      if(filter==1 && kind!=ElectricalConsumerKind.lighting)return false;
      if(filter==2 && kind!=ElectricalConsumerKind.sockets)return false;
      if(filter==3 && issues[i]!.isEmpty)return false;
      return query.isEmpty || ['c${i+1}','с${i+1}',plan.title(i),
        for(final id in lines[i].pointIds) plan.names.points[id]?.label??'',
        if(board)plan.shared(i)??'',if(board)plan.label(i),
      ].any((s)=>s.toLowerCase().contains(query));
    }
    final shown=[for(var i=0;i<lines.length;i++) if(accept(i)) i];
    final incomplete=issues.values.where((v)=>v.isNotEmpty).length;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        Expanded(child:Text('Группы · ${shown.length} из ${lines.length}',style:ZamerTypography.h3)),
        IconButton(key:ValueKey('$prefix-search'),tooltip:search?'Закрыть поиск':'Найти группу',
          onPressed:()=>setState((){search=!search;query='';}),
          icon:Icon(search?Icons.close:Icons.search_rounded)),
      ]),
      if(search) TextField(key:ValueKey('$prefix-query'),autofocus:true,
        decoration:InputDecoration(isDense:true,hintText:'Номер, помещение или прибор',
          filled:true,border:OutlineInputBorder(borderRadius:BorderRadius.circular(14))),
        onChanged:(s)=>setState(()=>query=s.toLowerCase().trim())),
      SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
        for(final (n,label) in ['Все','Свет','Розетки','Проверить · $incomplete'].indexed)
          Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(
            key:ValueKey('$prefix-filter-$n'),selected:filter==n,showCheckmark:false,
            label:Text(label),visualDensity:VisualDensity.compact,
            onSelected:(_)=>setState(()=>filter=n))),
      ])),
      const SizedBox(height:6),
      if(shown.isEmpty) Padding(padding:const EdgeInsets.symmetric(vertical:16),
        child:Text(lines.isEmpty?'Добавь точки на плане.':'Нет совпадений. Измени фильтр или запрос.',style:_muted)),
      for(final i in shown) lineCard(i,totals[i],issues[i]!),
    ]);
  }

  Widget lineCard(int i,ElectricalGroupTotals t,List<String> warnings){
    final line=plan.lines[i],open=expanded==line.id;
    final light=line.kind==ElectricalConsumerKind.lighting;
    final accent=light?_peach:line.kind==ElectricalConsumerKind.sockets?_mint:const Color(0xffa4caff);
    final location=widget.din?.places[i];
    final current=plan.amps(i);
    final plate=plan.device(i);
    final power=current==null?'—':'${current.toStringAsFixed(2).replaceAll(".",",")} А';
    final mechanism=plate?.protection==ElectricalProtection.rcbo?'Дифавтомат':
      plan.shared(i)??'Автомат';
    final status=board?(plate?.breakerAmps==null?'Нет номинала':'$mechanism · ${plan.label(i)}'):
      t.missing.isNotEmpty?'Уточнить · ${t.missing.length}':t.estimates>0?'Оценка · ${t.estimates}':'Расчёт · $power';
    return AnimatedContainer(key:ValueKey('$prefix-card-${line.id}'),duration:_duration,
      margin:const EdgeInsets.only(bottom:9),clipBehavior:Clip.antiAlias,
      decoration:BoxDecoration(
        color:Color.alphaBlend(accent.withValues(alpha:open ? 0.08 : 0.025),ZamerColors.surface),
        borderRadius:BorderRadius.circular(17),
        border:Border.all(color:open?accent.withValues(alpha:.62):Colors.white12)),
      child:Material(type:MaterialType.transparency,child:Column(children:[
        InkWell(key:ValueKey('$prefix-line-$i'),onTap:()=>setState(()=>expanded=open?null:line.id),
          child:Padding(padding:const EdgeInsets.all(12),child:Row(children:[
            Container(width:42,height:52,decoration:BoxDecoration(color:accent.withValues(alpha:.12),
              borderRadius:BorderRadius.circular(12)),child:Column(mainAxisAlignment:MainAxisAlignment.center,children:[
                Icon(light?Icons.lightbulb_outline:line.kind==ElectricalConsumerKind.sockets?
                  Icons.power_outlined:Icons.bolt_rounded,size:19,color:accent),
                FittedBox(child:Text('C${i+1}',style:TextStyle(color:accent,fontWeight:FontWeight.w700))),
              ])),
            const SizedBox(width:10),
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(plan.title(i),maxLines:2,overflow:TextOverflow.ellipsis,
                style:const TextStyle(fontSize:14,fontWeight:FontWeight.w700)),
              const SizedBox(height:3),
              Text(status,style:_muted.copyWith(color:warnings.isEmpty?_mint:_peach)),
              Text(board && location!=null?'Рейка ${location.row+1} · место ${location.slot+1}':
                '${t.count} точ. · ${line.phase.name.toUpperCase()}',style:_muted),
            ])),
            const SizedBox(width:6),
            ConstrainedBox(constraints:const BoxConstraints(maxWidth:72),child:Column(
              crossAxisAlignment:CrossAxisAlignment.end,children:[
                FittedBox(child:Text(t.calculated,style:TextStyle(color:accent,fontWeight:FontWeight.w700))),
                AnimatedRotation(turns:open ? 0.5 : 0.0,duration:_duration,child:const Icon(Icons.expand_more,size:19)),
              ])),
          ]))),
        AnimatedSize(duration:_duration,curve:Curves.easeOutCubic,alignment:Alignment.topCenter,
          child:!open?const SizedBox(width:double.infinity):Padding(padding:const EdgeInsets.fromLTRB(12,0,12,10),
            child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              const Divider(height:12),
              Text('Установлено ${t.power}   ·   Расчёт ${t.calculated}   ·   $power',style:_muted),
              if(t.missing.isNotEmpty) const Text('* Расчёт неполный',style:_muted),
              if(t.estimates>0) const Text('Есть оценочные мощности',style:_muted),
              if(board && warnings.isNotEmpty) Text(warnings.join(' · '),style:_muted.copyWith(color:_peach)),
              const SizedBox(height:6),
              for(final id in line.pointIds)
                if(plan.names.points[id]!=null) pointRow(i,plan.names.points[id]!),
              Wrap(spacing:4,children:[
                TextButton.icon(key:ValueKey('$prefix-show-$i'),onPressed:()=>widget.locate(i,line.pointIds.first),
                  icon:const Icon(Icons.map_outlined,size:16),label:const Text('На плане')),
                TextButton.icon(key:ValueKey('$prefix-device-$i'),onPressed:()=>widget.device(i),
                  icon:const Icon(Icons.electrical_services,size:16),label:const Text('Защита')),
                if(plan.floor.electricalDesignDraft!=null) TextButton.icon(
                  onPressed:()=>widget.phase(i),icon:const Icon(Icons.tune,size:16),label:const Text('Фаза')),
              ]),
            ]))),
      ])));
  }

  Widget pointRow(int i,ElectricalPoint point){
    final c=plan.result.consumers[point.id];
    return Row(children:[
      Expanded(child:InkWell(key:ValueKey('$prefix-edit-${point.id}'),onTap:()=>widget.load(point),
        child:Padding(padding:const EdgeInsets.symmetric(vertical:9),child:Row(children:[
          Expanded(child:Text(plan.names.point(point.id),maxLines:2,overflow:TextOverflow.ellipsis,
            style:const TextStyle(fontSize:13))),
          const SizedBox(width:6),
          Text(c?.installedWatts==null?'Задать':'${c!.estimated?"≈ ":""}${electricalWatts(c.installedWatts)}',
            style:_muted.copyWith(color:_peach)),
          const SizedBox(width:4),const Icon(Icons.edit_outlined,size:14,color:_peach),
        ])))),
      IconButton(key:ValueKey('$prefix-locate-${point.id}'),tooltip:'Показать точку на плане',
        onPressed:()=>widget.locate(i,point.id),icon:const Icon(Icons.my_location,size:18)),
    ]);
  }
}

class PhaseBalance extends StatelessWidget{
  const PhaseBalance(this.plan,{super.key});
  final PanelPlan plan;
  @override
  Widget build(BuildContext context){
    final phases=plan.result.phaseWatts;
    final sum=phases.values.fold(0.0,(a,b)=>a+b);
    final skew=plan.result.imbalancePercent;
    return Card(child:Padding(padding:const EdgeInsets.all(14),child:Column(
      crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Доли нагрузки · перекос ${skew==null?"—":"${skew.toStringAsFixed(1)}%"}',style:ZamerTypography.h3),
        if(plan.result.demandWatts==null)const Text('По заполненным данным',style:_muted),
        for(final (phase,color) in const [(ElectricalPhase.l1,_peach),(ElectricalPhase.l2,_mint),
          (ElectricalPhase.l3,Color(0xffacaaff))])
          Padding(padding:const EdgeInsets.only(top:10),child:Row(children:[
            SizedBox(width:30,child:Text(phase.name.toUpperCase(),style:_muted)),
            Expanded(child:TweenAnimationBuilder<double>(duration:const Duration(milliseconds:330),
              tween:Tween(begin:0.0,end:sum==0?0.0:(phases[phase]??0)/sum),
              builder:(_,v,w)=>LinearProgressIndicator(value:v,color:color,backgroundColor:Colors.white12,
                borderRadius:BorderRadius.circular(6),minHeight:7))),
            SizedBox(width:82,child:Text(electricalWatts(phases[phase]),textAlign:TextAlign.end,style:_muted)),
          ])),
      ])));
  }
}

import 'package:flutter/material.dart';
import '../services/electrical_generation.dart';

class GenerationBar extends StatefulWidget {
  const GenerationBar({super.key,required this.data,required this.refresh,required this.save});
  final ElectricalGeneration data;
  final VoidCallback refresh,save;
  @override
  State<GenerationBar> createState()=>_GenerationBarState();
}

class _GenerationBarState extends State<GenerationBar> {
  int tab=0;
  static const gold=Color(0xFFFFD1A0);
  static const muted=TextStyle(color:Color(0xFFD4C8BB),fontSize:12,height:1.35);
  ElectricalGeneration get g=>widget.data;
  void change(VoidCallback action){
    action();
    widget.refresh();
  }
  String metres(double mm)=>'${(mm/1000).toStringAsFixed(1).replaceAll(".",",")} м';
  Widget section(int id,String label)=>ChoiceChip(key:ValueKey('generate-tab-$id'),
    showCheckmark:false,selected:id==tab,onSelected:(_)=>setState(()=>tab=id),
    label:Text(label,style:const TextStyle(fontSize:12)));
  Widget branch(GenerationBranch b) {
    final active=!g.excluded.contains(b.number);
    final open=g.focus==b;
    final box=b.box.label.trim().isEmpty?'Коробка':b.box.label;
    return Container(margin:const EdgeInsets.only(bottom:6),
      decoration:BoxDecoration(borderRadius:BorderRadius.circular(12),
        border:Border.all(color:open?gold:Colors.white12),
        color:open?gold.withValues(alpha:.06):Colors.white.withValues(alpha:.035)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          Checkbox(key:ValueKey('generate-c${b.number}'),value:active,onChanged:(_)=>change(()=>g.toggle(b))),
          Expanded(child:InkWell(onTap:()=>change((){
            if(!active)g.toggle(b);
            g.focus=open?null:b;
          }),child:Padding(padding:const EdgeInsets.symmetric(vertical:8),
            child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text(b.caption,style:TextStyle(fontSize:13,fontWeight:FontWeight.w700,
                color:active?gold:Colors.white54)),
              Text('$box${b.isNew?" · новая":""}  /  ${b.network.cables.length} каб.  /  ${metres(b.length)}',style:muted),
              if(b.suggestion!=null)Text('Предложен выключатель · ${g.names.point(b.suggestion!.pointId)}',style:muted),
            ])))),
          IconButton(key:ValueKey('generate-details-${b.number}'),tooltip:'Кабели и клеммы',
            icon:Icon(open?Icons.expand_less:Icons.expand_more),onPressed:()=>change((){
              if(!active)g.toggle(b); g.focus=open?null:b;
            })),
        ]),
        if(open) Padding(padding:const EdgeInsets.fromLTRB(13,0,12,10),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            for(final item in b.controls)
              Text('${item.name} · ${item.controllers.map((v)=>"${g.names.point(v.pointId)} (кл. ${v.channel})").join("  →  ")}',style:muted.copyWith(color:gold)),
            const Divider(),
            for(final (j,c) in b.network.cables.indexed)
              Text('K${j+1}  ${c.toPointId==b.box.id?"Вход":"Выход"} · ${g.names.point(c.toPointId==b.box.id?c.fromPointId:c.toPointId)} · ${c.cores.length} жил.',style:muted),
            const Divider(),
            for(final t in b.network.terminals)
              Text(b.terminalText(t),style:muted.copyWith(color:const Color(0xFF9DDED1))),
            const SizedBox(height:6),
            const Text('K2.1 — кабель 2, жила 1. T — связи между переключателями.',style:muted),
          ])),
      ]));
  }
  @override
  Widget build(BuildContext context) {
    final data=g;
    final current=data.focus;
    final list=current==null?data.branches:[current,...data.branches.where((b)=>b!=current)];
    return Material(color:const Color(0xFF211E1B),borderRadius:const BorderRadius.vertical(top:Radius.circular(20)),
      child:Padding(padding:const EdgeInsets.fromLTRB(12,9,12,6),
        child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('Коробки · ${data.chosen.length}   Кабели · ${data.cableCount}   ${metres(data.length)}',
            style:const TextStyle(fontSize:14,fontWeight:FontWeight.w700)),
          SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
            section(0,'Группы'),const SizedBox(width:5),
            if(data.automatic)section(2,'Щит'),
            section(1,'Пропуски · ${data.skipped.length}'),const SizedBox(width:5),
            FilterChip(key:const ValueKey('generate-lights'),label:const Text('Связи света',style:TextStyle(fontSize:12)),
              selected:data.suggest,onSelected:(v)=>change((){data.suggest=v;data.rebuild();tab=0;})),
          ])),
          if(data.panel==null)Text(data.panels.isEmpty?'Добавь щит на плане.':'Выбери щит на плане.',style:muted)
          else SizedBox(height:(MediaQuery.sizeOf(context).height*.21).clamp(90,196).toDouble(),
            child:ListView(key:ValueKey('generation-$tab-${current?.number}'),padding:EdgeInsets.zero,children:[
              if(tab==0)...[
                if(list.isEmpty) const Text('Нет свободных групп. Открой «Пропуски» или проверь нагрузки.',style:muted),
                if(!data.suggest && current==null) const Text('«Связи света» подберут свободный выключатель в комнате.',style:muted),
                for(final b in list)branch(b),
              ] else if(tab==2)...[
                for(final message in data.boardReport)Padding(padding:const EdgeInsets.only(bottom:7),child:Text(message,style:muted)),
                const Text('Выбор групп меняет трассы. Щит рассчитан для всех нагрузок плана.',style:muted),
              ] else ...[
                if(data.skipped.isEmpty)const Text('Все группы включены в предложение.',style:muted),
                for(final message in data.skipped)
                  Padding(padding:const EdgeInsets.only(bottom:8),child:Text(message,style:muted)),
              ]
            ])),
          if(data.boardReport.isNotEmpty)Text(data.boardReport.take(2).join(' · '),style:muted,maxLines:2,overflow:TextOverflow.ellipsis),
          Text(data.error??'Эскиз по потолку, без запаса. Проверь препятствия, жилы и сечения до монтажа.',
            style:muted.copyWith(color:data.error==null?null:const Color(0xFFFF9985))),
          Row(children:[
            Checkbox(key:const ValueKey('generate-confirm'),value:data.confirmed,
              onChanged:!data.actionable || data.error!=null?null:(v)=>change(()=>data.confirmed=v==true)),
            Expanded(child:InkWell(onTap:!data.actionable || data.error!=null?null:
              ()=>change(()=>data.confirmed=!data.confirmed),
              child:Text('Принять схемы\nКлемм · ${data.spliceCount}',style:muted))),
            FilledButton(key:const ValueKey('generate-save'),onPressed:data.ready?widget.save:null,
              child:const Text('Применить')),
          ])
        ])));
  }
}

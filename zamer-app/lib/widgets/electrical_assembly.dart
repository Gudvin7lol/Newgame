import '../models/electrical_design_draft.dart';
import 'package:flutter/material.dart';
import '../services/electrical_din_layout.dart';
import '../services/electrical_schemes.dart';
import '../services/electrical_p36.dart';
import '../models/electrical_network.dart';

BoxDecoration _surface()=>BoxDecoration(borderRadius:BorderRadius.circular(22),border:Border.all(color:Colors.white12),
  gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xff342f2b),Color(0xff242221)]));

class _Module extends CustomPainter{
  const _Module(this.tint,this.empty,this.km,this.active,this.span);
  final Color tint;
  final bool empty,km,active;
  final int span;
  @override
  void paint(Canvas c,Size s){
    final p=Paint();
    final w=s.width;
    void bar(double x,double y,double width,double h,Color color,[double radius=1]){
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x,y,width,h),Radius.circular(radius)),p..color=color);
    }
    if(empty){
      bar(w/2-2,38,4,4,Colors.black54,3);return;
    }
    bar(0,2,w,78,Colors.black54,4);
    bar(.5,0,w-1,77,active?tint:const Color(0xffb3afa7),3);
    bar(1.5,1,w-3,74,km?const Color(0xffacd8ce):const Color(0xffdedbd2),2);
    for(int j=0;j<span;j++){
      final x=w*(j+.5)/span;
      for(final y in [8.0,68.0]){
        c.drawCircle(Offset(x,y),4.6,p..color=const Color(0xff8d8982));
        c.drawCircle(Offset(x,y),3.7,p..color=const Color(0xff403f3c));
        c.drawCircle(Offset(x,y),2.7,p..color=const Color(0xffa4a39e));
        c.drawLine(Offset(x-2,y-1.6),Offset(x+2,y+1.6),p..color=Colors.black87..strokeWidth=1.2);
      }
    }
    bar(0,16,w,46,const Color(0xff9b988f),2);
    bar(0,15,w,44,const Color(0xfff1eee8),2);
    bar(2,18,w-4,4,tint==_gold?const Color(0xffcc803d):km?const Color(0xff278977):const Color(0xff4076a3));
    bar(3,25,w-6,1,Colors.black38);
    if(km){
      bar(5,32,w-10,15,const Color(0xff316255),2);
      bar(w/2-3,36,6,6,_mint,3);
    }else{
      bar(2,30,w-4,21,const Color(0xff292928),2);
      bar(3,33,w-6,13,const Color(0xff525555),2);
      for(final y in [34.0,37.0,40.0])bar(4,y,w-8,1,Colors.white38);
    }
    bar(3,54,w-6,1,Colors.black38);
  }
  @override
  bool shouldRepaint(_Module old)=>old.active!=active||old.km!=km||old.tint!=tint||old.empty!=empty||old.span!=span;
}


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
      cards.add(Container(margin:const EdgeInsets.only(top:8),padding:const EdgeInsets.all(14),
        decoration:_surface(),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Row(children:[
            Container(width:42,height:42,decoration:BoxDecoration(color:_gold.withValues(alpha:.12),borderRadius:BorderRadius.circular(14)),
              child:const Icon(Icons.power_settings_new_rounded,color:_gold)),
            const SizedBox(width:10),Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('Мастер · ${p.names.point(m.id)}',style:_bold.copyWith(fontSize:16)),
              Text('Светильников · ${lamps.length}',style:_small),
            ])),
          ]),
          for(final i in affected)InkWell(onTap:()=>widget.open(i),child:Padding(padding:const EdgeInsets.symmetric(vertical:11),
            child:Row(children:[const Icon(Icons.lightbulb_outline,color:_gold,size:18),const SizedBox(width:8),
              Expanded(child:Text('C${i+1}  ·  ${p.title(i)}',style:_small)),const Icon(Icons.chevron_right,size:18)]))),
          const Divider(color:Colors.white12,height:16),
          Text('Контактор KM${n+1}  ·  примерка',style:_bold),
          if(reason!=null)Text(reason,style:_small.copyWith(color:_gold)) else ...[
            const SizedBox(height:10),
            Row(children:[for(final w in [1,2,3,4])Expanded(child:Padding(padding:const EdgeInsets.symmetric(horizontal:2),
              child:Semantics(button:true,selected:width==w,child:GestureDetector(key:ValueKey('km-${m.id}-$w'),
                onTap:()=>setState(()=>widths[m.id]=width==w?0:w),
                child:AnimatedContainer(duration:_motion(context),height:44,alignment:Alignment.center,
                  decoration:BoxDecoration(color:width==w?_gold:Colors.white.withValues(alpha:.065),borderRadius:BorderRadius.circular(12)),
                  child:Text('$w М',style:_bold.copyWith(color:width==w?Colors.black:Colors.white)))))))]),
            const SizedBox(height:8),
            AnimatedSize(duration:_motion(context),child:Text(width==0?'Выбери ширину в модулях':pos==null?'Нет смежных мест':
              'Рейка ${pos.row+1}   ·   ${width==1?"место":"места"} ${pos.slot+1}${width==1?"":"–${pos.slot+width}"}',
              key:width==0?null:ValueKey('fit-${m.id}'),style:_bold.copyWith(color:pos==null?_gold:_mint))),
          ],
          const SizedBox(height:8),
          const Text('Модель и защита не выбраны. Примерка не сохраняется в проекте и смете.',style:_small),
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
        final i=row[c],start=c++;
        if(i!=null&&i!=-1){while(c<row.length&&row[c]==i){c++;}}
        final w=c-start;
        final name=i==null?'':i==-1?'Р':code(i);
        final dim=i==null||i==-1;
        final km=i!=null&&i<=-10000;
        final active=!dim&&(i==current||related.contains(i));
        final missing=i!=null&&i>=0&&p.device(i)?.breakerAmps==null;
        final tint=km?_mint:missing?_gold:const Color(0xff83bafe);
        items.add(Expanded(flex:w,child:Semantics(button:!dim,label:'Рейка ${r+1}, место ${start+1}, $name',
          child:GestureDetector(behavior:HitTestBehavior.opaque,key:ValueKey('cab-$r-$start'),
            onTap:dim?null:()=>setState(()=>selected=i==current?null:i),
            child:AnimatedContainer(duration:_motion(context),padding:const EdgeInsets.symmetric(horizontal:1,vertical:5),
              decoration:BoxDecoration(color:active?tint.withValues(alpha:.21):Colors.transparent,borderRadius:BorderRadius.circular(7)),
              child:Column(children:[
                SizedBox(height:17,child:FittedBox(fit:BoxFit.scaleDown,child:Text(w==1?'${start+1}':'${start+1}–${start+w}',style:_small.copyWith(fontSize:10)))),
                const SizedBox(height:5),
                SizedBox(height:80,width:double.infinity,child:CustomPaint(painter:_Module(tint,dim,km,active,w))),
                const SizedBox(height:6),
                SizedBox(height:17,child:FittedBox(fit:BoxFit.scaleDown,child:Text(name,style:_bold.copyWith(fontSize:11,color:active||km?tint:Colors.white)))),
              ]))))));
      }
      return Padding(padding:const EdgeInsets.only(top:14),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[Text('DIN  ${(r+1).toString().padLeft(2,"0")}',style:_bold.copyWith(letterSpacing:1.2)),
          const Spacer(),Text('${row.length} мод.',style:_small)]),
        const SizedBox(height:6),
        LayoutBuilder(builder:(context,b)=>SingleChildScrollView(scrollDirection:Axis.horizontal,child:SizedBox(
          width:b.maxWidth<row.length*21.0?row.length*21.0:b.maxWidth,child:Stack(alignment:Alignment.center,children:[
            Container(height:29,decoration:const BoxDecoration(gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
              colors:[Color(0xff777675),Color(0xff393939),Color(0xff575757),Color(0xff878785)],stops:[0,.13,.9,1]))),
            Row(children:items),
          ])))),
      ]));
    }
    final reserved=d.cabinet.reserved;
    final fitted=grid.expand((e)=>e).where((i)=>i!=null&&i<=-10000).length;
    final used=d.capacity-remaining-reserved-fitted;
    final missingCount=p.lines.indexed.where((e)=>p.device(e.$1)?.breakerAmps==null).length;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Container(padding:const EdgeInsets.all(14),decoration:_surface(),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:[
          for(final v in [(used,'Занято',Colors.white),(fitted,'Примерка',_mint),(remaining,'Свободно',_gold)])
            Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('${v.$1}',style:TextStyle(color:v.$3,fontSize:26,fontWeight:FontWeight.w600)),
              Text(v.$2,style:_small),
            ])),
        ]),
        const SizedBox(height:12),
        ClipRRect(borderRadius:BorderRadius.circular(6),child:Row(children:[
          for(final item in [(used,const Color(0xffe4d7c6)),(fitted,_mint),(reserved,const Color(0xff897970)),(remaining,Colors.white12)])
            if(item.$1>0)Expanded(flex:item.$1,child:Container(height:5,color:item.$2)),
        ])),
        if(reserved>0)Text('Резерв · $reserved М',style:_small),
        if((remaining+reserved)*100<d.capacity*d.cabinet.reservePercent)const Text('Запас меньше заданного',style:TextStyle(color:_gold)),
        for(final (r,row) in grid.indexed)rowView(r,row),
        if(missingCount>0)Padding(padding:const EdgeInsets.only(top:6),child:Row(children:[
          const Icon(Icons.circle,size:8,color:_gold),const SizedBox(width:8),
          Expanded(child:Text('Без номинала · $missingCount',style:_small)),
        ])),
        const SizedBox(height:5),
        const Text('Нажми на модуль, чтобы увидеть его группу',style:_small),
      ])),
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
    int count=0;
    String? lastNode;
    ({String circuit,String group,int step})? lastKey;
    Widget station(String id){
      final parts=nodes[id]!.split(' · ');
      return Row(children:[
        Container(width:44,height:44,decoration:BoxDecoration(borderRadius:BorderRadius.circular(14),
          gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,colors:[Color(0xfff4ddbc),Color(0xffc7a688)])),
          child:const Icon(Icons.switch_left_rounded,color:Color(0xff30251f),size:28)),
        const SizedBox(width:12),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(parts.length>2?parts.sublist(1,parts.length-1).join(' · '):parts.first,style:_bold.copyWith(fontSize:16)),
          Text('${parts.length>2?"${parts.first}   /   ":""}${parts.last.replaceFirst("Кл.","Клавиша")}',style:_small),
        ])),
      ]);
    }
    for(final k in keys){
      final pair=pairs[k]!,a=pair['A'],b=pair['B'];
      if(a==null||b==null||pair.length!=2||!ends[a.id]!.containsAll(ends[b.id]!)){incomplete=true;continue;}
      final prev=(circuit:k.circuit,group:k.group,step:k.step-1);
      final next=(circuit:k.circuit,group:k.group,step:k.step+1);
      final before=ends[pairs[prev]?['A']?.id];
      final after=ends[pairs[next]?['A']?.id];
      final both=ends[a.id]!;
      final start=before?.intersection(both);
      final finish=after?.intersection(both);
      final from=start?.length==1?start!.first:finish?.length==1?both.firstWhere((e)=>e!=finish!.first):both.first;
      final to=both.firstWhere((e)=>e!=from);
      final join=lastNode==from&&lastKey==prev;
      if(!join){
        cards.add(Padding(padding:const EdgeInsets.only(top:10,bottom:6),child:Text('ЦЕПЬ  T${k.group}',style:_small.copyWith(letterSpacing:1.6,fontSize:10))));
        cards.add(station(from));
      }
      cards.add(Row(children:[
        SizedBox(width:44,height:63,child:Row(mainAxisAlignment:MainAxisAlignment.center,children:[
          for(final color in [_gold,_mint])Container(width:3,margin:const EdgeInsets.symmetric(horizontal:3),color:color),
        ])),
        const SizedBox(width:10),
        for(final side in ['A','B'])Expanded(child:Padding(padding:const EdgeInsets.only(right:5),
          child:Material(color:(side=='A'?_gold:_mint).withValues(alpha:.11),borderRadius:BorderRadius.circular(13),
            child:InkWell(key:ValueKey('pair-${pair[side]!.id}'),borderRadius:BorderRadius.circular(13),onTap:()=>open(pair[side]!.id),
              child:Container(height:45,alignment:Alignment.center,padding:const EdgeInsets.symmetric(horizontal:5),
                child:FittedBox(fit:BoxFit.scaleDown,child:Text('$side   ·   ${pair[side]!.mark.split("·").first.trim()}',
                  style:_bold.copyWith(color:side=='A'?_gold:_mint)))))))),
      ]));
      cards.add(station(to));
      lastNode=to;lastKey=k;count++;
    }
    if(cards.isEmpty&&!incomplete)return const SizedBox.shrink();
    return Material(type:MaterialType.transparency,child:ExpansionTile(key:const ValueKey('traveller-view'),tilePadding:EdgeInsets.zero,
      childrenPadding:const EdgeInsets.only(bottom:8),expandedCrossAxisAlignment:CrossAxisAlignment.stretch,
      title:const Text('Проходные выключатели',style:_bold),
      subtitle:Text(incomplete?'Проверь пары жил A и B':'Участков · $count    /    Нажми A или B',style:_small),
      children:[...cards,if(incomplete)const Text('Неполная или неоднозначная пара. Проверь жилы и клеммы.',style:TextStyle(color:_gold))]));
  }
}

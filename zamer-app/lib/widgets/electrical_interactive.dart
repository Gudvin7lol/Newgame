import 'electrical_studio.dart';
import 'electrical_assembly.dart';
import 'package:flutter/material.dart';
import 'electrical_pictorial.dart';
import '../models/electrical_network.dart';
import '../services/electrical_auto_groups.dart';
import '../services/electrical_design_engine.dart';
import '../services/electrical_din_layout.dart';

const _amber=Color(0xFFFFCF98), _mint=Color(0xFF91D8BF), _blue=Color(0xFF8BBFFA);
const _small=TextStyle(fontSize:12,color:Color(0xffcdc4b9));
const _bold=TextStyle(fontWeight:FontWeight.w700);
const _time=Duration(milliseconds:210);

class SoftEntry extends StatelessWidget{
  const SoftEntry({super.key,required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context)=>TweenAnimationBuilder<double>(
    duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:_time,
    curve:Curves.easeOutCubic,tween:Tween(begin:0.0,end:1.0),child:child,
    builder:(_,v,w)=>Opacity(opacity:v,child:Transform.translate(offset:Offset(0,9*(1-v)),child:w)));
}

class TestRocker extends StatelessWidget {
  const TestRocker({super.key,required this.down,required this.on,required this.label,required this.press});
  final bool down,on;
  final String label;
  final VoidCallback press;
  @override
  Widget build(BuildContext context){
    final duration=MediaQuery.disableAnimationsOf(context)?Duration.zero:_time;
    return Semantics(button:true,toggled:down,label:label,child:GestureDetector(
      behavior:HitTestBehavior.opaque,onTap:press,
      child:AnimatedContainer(duration:duration,width:124,margin:const EdgeInsets.fromLTRB(2,3,6,5),
        padding:const EdgeInsets.all(3),decoration:BoxDecoration(
          color:const Color(0xff171614),borderRadius:BorderRadius.circular(17),
          border:Border.all(color:on?_amber:Colors.white24),
          boxShadow:[BoxShadow(color:on?const Color(0x33ffb357):Colors.transparent,blurRadius:10)]),
        child:TweenAnimationBuilder<double>(duration:duration,curve:Curves.easeOutCubic,
          tween:Tween(end:down?1.0:0.0),builder:(_,v,w)=>Transform(
            alignment:Alignment.center,transform:Matrix4.identity()..setEntry(3,2,.002)..rotateX(.10-.2*v),
            child:DecoratedBox(decoration:BoxDecoration(borderRadius:BorderRadius.circular(13),
              gradient:LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,colors:[
                Color.lerp(const Color(0xff514e49),const Color(0xff27241f),v)!,
                Color.lerp(const Color(0xff282724),const Color(0xff5b4b3b),v)!])),
              child:Column(mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
                AnimatedContainer(duration:duration,width:on?28:12,height:3,decoration:BoxDecoration(
                  color:on?_amber:Colors.white30,borderRadius:BorderRadius.circular(4),
                  boxShadow:[BoxShadow(color:on?_amber:Colors.transparent,blurRadius:7)])),
                Padding(padding:const EdgeInsets.symmetric(horizontal:5),child:Text(label,
                  style:const TextStyle(fontSize:12,fontWeight:FontWeight.w600,color:Colors.white),
                  maxLines:1,overflow:TextOverflow.ellipsis)),
                AnimatedSwitcher(duration:duration,child:Text(on?'Свет включён':'Свет выключен',
                  key:ValueKey(on),style:TextStyle(fontSize:10,color:on?_amber:Colors.white60))),
              ])))))));
  }
}

class EnergyHeader extends StatelessWidget {
  const EnergyHeader(this.result,{super.key,this.din});
  final ElectricalDesignResult result;
  final ElectricalDinLayout? din;
  @override
  Widget build(BuildContext context){
    final totals=ElectricalGroupTotals(result),d=din;
    final count=result.lines.length;
    final known=result.lines.where((l)=>l.demandWatts!=null && !l.pointIds.any((id)=>result.consumers[id]?.estimated==true)).length;
    final pct=d!=null?d.used/d.capacity:count==0?0.0:known/count;
    Widget metric(String title,String value,Color color)=>Expanded(child:Column(
      crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(title,style:_small,maxLines:1,overflow:TextOverflow.ellipsis),
        FittedBox(fit:BoxFit.scaleDown,child:Text(value,style:TextStyle(color:color,fontSize:19,fontWeight:FontWeight.w700))),
      ]));
    return Container(margin:const EdgeInsets.only(bottom:10),padding:const EdgeInsets.all(14),
      decoration:BoxDecoration(borderRadius:BorderRadius.circular(19),
        border:Border.all(color:Colors.white12),gradient:const LinearGradient(
          colors:[Color(0xff40352c),Color(0xff242421)],begin:Alignment.topLeft,end:Alignment.bottomRight)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Row(children:d==null?[
          metric('Установлено',totals.power,_amber),metric('Расчёт',totals.calculated,_mint),
          metric('Линий','$count',Colors.white)
        ]:[
          metric('Ввод',d.design.settings.inputBreakerAmps==null?'—':'${d.design.settings.inputBreakerAmps!.toStringAsFixed(1)} А',_amber),
          metric('Модули','${d.used}/${d.capacity}',Colors.white),
          metric('Запас','${(100*d.spare/d.capacity).floor()}%',_mint)
        ]),
        const SizedBox(height:12),
        TweenAnimationBuilder<double>(duration:const Duration(milliseconds:360),
          tween:Tween(begin:0.0,end:pct),builder:(_,v,child)=>LinearProgressIndicator(
            borderRadius:BorderRadius.circular(6),minHeight:6,value:v,color:d==null?_mint:_amber,backgroundColor:Colors.white12)),
        const SizedBox(height:8),
        Text(d!=null?'Реек · ${d.rows}    Общих УЗО · ${d.heads.where((h)=>h.line!=null).length}    Линий · $count':
          'Без оценок · $known из $count линий${totals.estimates>0?"   /   Оценочных точек · ${totals.estimates}":""}'
          '${totals.missing.isEmpty?"":"   /   * Неполные данные"}',style:_small),
      ]));
  }
}

class BoxTrace extends StatefulWidget {
  const BoxTrace({super.key,required this.cables,required this.terminals,required this.name,this.numbers=const {},this.role});
  final Map<String,String> numbers;
  final String Function(ElectricalCableRecord)? role;
  final List<ElectricalCableRecord> cables;
  final List<ElectricalTerminalRecord> terminals;
  final String Function(ElectricalCableRecord) name;
  @override
  State<BoxTrace> createState()=>_BoxTraceState();
}
class _BoxTraceState extends State<BoxTrace> {
  bool full=false;
  String number(ElectricalCableRecord c)=>widget.numbers[c.id]??'К${widget.cables.indexOf(c)+1}';
  String endpoint(ElectricalCableRecord c){
    final role=widget.role?.call(c);
    final name=widget.name(c);
    return role==null||role==name?name:'$role · $name';
  }
  String wire(ElectricalCableCore core){
    final key=core.mark.replaceFirst('Кл. ','Клавиша ');
    return switch(core.purpose){
      ElectricalCorePurpose.phase=>key.contains('Клавиша')?'$key · питание':'Питание L',
      ElectricalCorePurpose.neutral=>'Нейтраль N',
      ElectricalCorePurpose.protectiveEarth=>'Защитный PE',
      ElectricalCorePurpose.switchedPhase=>key.contains('· T')?'$key · между выключателями':'$key · к свету',
      ElectricalCorePurpose.signal=>'Сигнал',
      ElectricalCorePurpose.shield=>'Экран',
      _=>key.isEmpty?'Назначение не задано':key,
    };
  }
  String caption(ElectricalTerminalRecord t){
    if(RegExp(r'· T\d+\.\d+[AB]$').hasMatch(t.mark))return 'Между выключателями · ${t.mark.endsWith("A")?"A":"B"}';
    if(t.mark.contains('· L′'))return 'От выключателя к свету';
    final roles=widget.cables.expand((c)=>c.cores.where((w)=>t.members.any((r)=>r.cableId==c.id&&r.coreId==w.id)))
      .map((w)=>w.purpose).toSet();
    return switch(roles.length==1?roles.first:null){
      ElectricalCorePurpose.phase=>'Фаза',
      ElectricalCorePurpose.neutral=>'Нейтраль',
      ElectricalCorePurpose.protectiveEarth=>'Защитный проводник',
      ElectricalCorePurpose.switchedPhase=>'После выключателя',
      _=>'Соединение',
    };
  }
  String? focus;
  String? cableFocus;
  Color tone(ElectricalCableCore core)=>switch(core.purpose){
    ElectricalCorePurpose.phase=>const Color(0xfff19872),
    ElectricalCorePurpose.neutral=>_blue,
    ElectricalCorePurpose.protectiveEarth=>_mint,
    ElectricalCorePurpose.switchedPhase=>core.mark.contains('· T')?const Color(0xffc7a6ff):_amber,
    _=>Colors.white54,
  };
  Widget terminal(ElectricalTerminalRecord t,List<ElectricalTerminalRecord> list){
    final cables=widget.cables;
    final n=list.indexOf(t);
    final tag=t.mark.isEmpty?'X${widget.terminals.indexOf(t)+1}':t.mark;
    ContactView member(ElectricalCoreReference r){
      final i=cables.indexWhere((c)=>c.id==r.cableId);
      final core=i<0?null:cables[i].cores.where((w)=>w.id==r.coreId).firstOrNull;
      return (id:r.key,title:i<0?'Кабель удалён':endpoint(cables[i]),
        core:core==null?'Не найдена жила · ${r.key}':'${number(cables[i])} · жила ${core.id}',
        note:core==null?'Проверь схему':[wire(core),if(cables[i].cableSpec!=null)cables[i].cableSpec!].join(' · '),
        color:core==null?Colors.redAccent:tone(core),found:core!=null);
    }
    return SoftEntry(key:ValueKey('terminal-${t.id}'),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Row(children:[
        IconButton(key:const ValueKey('terminal-prev'),tooltip:'Предыдущее соединение',
          onPressed:n<=0?null:()=>setState(()=>focus=list[n-1].id),icon:const Icon(Icons.chevron_left)),
        Expanded(child:Text('Соединение ${n+1} из ${list.length}',style:_small,textAlign:TextAlign.center)),
        IconButton(key:const ValueKey('terminal-next'),tooltip:'Следующее соединение',
          onPressed:n==list.length-1?null:()=>setState(()=>focus=list[n+1].id),icon:const Icon(Icons.chevron_right)),
      ]),
      ContactBlock(key:ValueKey(t.id),tag:tag,name:caption(t),rows:t.members.map(member).toList()),
      if(cableFocus!=null)TextButton(onPressed:()=>setState(()=>focus=null),child:const Text('К выбранному кабелю')),
      TextButton(key:const ValueKey('terminal-reset'),onPressed:()=>setState((){
        focus=null;cableFocus=null;full=false;
      }),child:const Text('Показать все соединения')),
    ]));
  }
  @override
  Widget build(BuildContext context){
    final cables=widget.cables;
    final chosen=cables.where((c)=>c.id==cableFocus).firstOrNull;
    final all=widget.terminals;
    final relevant=chosen==null?all:all.where((t)=>t.members.any((r)=>r.cableId==chosen.id)).toList();
    final selected=relevant.where((t)=>t.id==focus).firstOrNull;
    final terms=selected==null?relevant:[selected];
    final ends={for(final (j,t) in terms.indexed)for(final r in t.members)r.key:j};
    final rows=[for(final (i,c) in cables.indexed)for(final core in c.cores)
      if((selected==null && (chosen==null || chosen.id==c.id))||ends.containsKey('${c.id}/${core.id}'))
        (i:i,core:core,to:ends['${c.id}/${core.id}'])];
    final active=terms.indexWhere((t)=>t.id==focus);
    final height=rows.length*46.0;
    final step=terms.isEmpty?0.0:height/terms.length;
    final used=all.expand((t)=>t.members.map((r)=>r.key)).toSet();
    final free=cables.expand((c)=>c.cores.where((w)=>!used.contains('${c.id}/${w.id}'))).length;
    final paths=<({double y,double end,Color color,int id})>[
      for(final (n,r) in rows.indexed)if(r.to!=null)
        (y:46*(n+.5),end:step*(r.to!+.5),color:tone(r.core),id:r.to!),
    ];
    void pick(int id){
      setState(()=>focus=active==id?null:terms[id].id);
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(!mounted)return;
        Scrollable.ensureVisible(context,alignment:0,
          duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:_time,curve:Curves.easeOutCubic);
      });
    }
    return Container(key:const ValueKey('box-trace'),margin:const EdgeInsets.symmetric(vertical:10),
      padding:const EdgeInsets.all(10),decoration:BoxDecoration(color:const Color(0xff1e1c1b),
        borderRadius:BorderRadius.circular(18),border:Border.all(color:Colors.white12)),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('Клемм · ${all.length}    Свободных жил · $free',style:_small),
        if(!full||selected!=null)StudioBox(number:number,terms:relevant,cables:cables,selected:selected,tone:tone,
          choose:(t){if(selected==null){pick(terms.indexOf(t));}else{setState(()=>focus=t.id);}}),
        if(selected==null&&chosen==null)TravellerView(cables:cables,terms:all,
          label:(c)=>'${number(c)} · ${widget.name(c)}',
          open:(id)=>pick(terms.indexWhere((e)=>e.id==id))),
        if(selected==null)...[
        Material(type:MaterialType.transparency,child:ExpansionTile(
          tilePadding:EdgeInsets.zero,dense:true,initiallyExpanded:chosen!=null,
          title:Text(chosen==null?'Кабели · ${cables.length}':'Кабель ${number(chosen)}',style:_bold),
          children:[Wrap(spacing:6,runSpacing:2,children:[
          for(final c in cables)ChoiceChip(key:ValueKey('box-cable-${c.id}'),showCheckmark:false,selected:chosen==c,
            label:Text('${number(c)} · ${endpoint(c)}',maxLines:2,overflow:TextOverflow.ellipsis,style:const TextStyle(fontSize:12)),
            visualDensity:VisualDensity.compact,labelPadding:const EdgeInsets.symmetric(horizontal:3),
            onSelected:(on)=>setState((){cableFocus=on?c.id:null;focus=null;})),
        ])])),
        ],
        if(selected==null && chosen==null)
          TextButton.icon(icon:Icon(full?Icons.view_list_outlined:Icons.account_tree_outlined),
            onPressed:()=>setState(()=>full=!full),label:Text(full?'Кратко':'Показать все жилы')),
        if(selected!=null)terminal(selected,relevant)
        else if(!full)...[
          if(chosen!=null)...[
            TextButton(onPressed:()=>setState(()=>cableFocus=null),child:const Text('Показать все соединения')),
            for(final w in chosen.cores.where((w)=>!used.contains('${chosen.id}/${w.id}')))
              Text('Жила ${w.id} · ${wire(w)} · свободна',style:_small),
          ],
          for(final (j,t) in terms.indexed) Material(color:Colors.transparent,child:ListTile(
            key:ValueKey('box-contact-${t.id}'),contentPadding:EdgeInsets.zero,
            title:Text(caption(t),style:_bold),
            subtitle:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              Text('${t.mark.isEmpty?"X${j+1}":t.mark} · жил ${t.members.length}',style:_small),
              for(final c in cables.where((c)=>t.members.any((r)=>r.cableId==c.id)))
                Row(children:[
                  Container(width:3,height:18,color:tone(c.cores.where((w)=>t.members.any((r)=>r.cableId==c.id&&r.coreId==w.id)).firstOrNull??ElectricalCableCore(id:'?'))),
                  const SizedBox(width:7),
                  Expanded(child:Text('${number(c)} · ${endpoint(c)}',style:_small)),
                ]),
            ]),
            trailing:const Icon(Icons.chevron_right),onTap:()=>pick(j))),
        ]else ...[
        const Text('Кабель и жила    →    Клемма',style:_bold),
        if(active>=0 || chosen!=null)
          TextButton(onPressed:()=>setState((){focus=null;cableFocus=null;}),
            child:const Text('Показать все соединения'))
        else const Text('Нажми на кабель, жилу или клемму. Цвет показывает роль жилы в проекте.',style:_small),
        if(terms.isEmpty) const Text('У этого кабеля нет соединений в коробке.',style:_small),
        const SizedBox(height:6),
        SizedBox(height:height,child:Row(children:[
          Expanded(flex:5,child:Column(children:[
            for(final r in rows) SizedBox(height:46,child:InkWell(onTap:r.to==null?null:()=>pick(r.to!),
              child:AnimatedOpacity(duration:_time,opacity:active<0||active==r.to?1:.32,
                child:Row(children:[Expanded(child:Column(mainAxisAlignment:MainAxisAlignment.center,
                  crossAxisAlignment:CrossAxisAlignment.start,children:[
                    Text('${number(cables[r.i])}.${r.core.id} · ${r.core.mark.isEmpty?"?":r.core.mark}',style:_small.copyWith(color:tone(r.core)),maxLines:1,overflow:TextOverflow.ellipsis),
                    Text(widget.name(cables[r.i]),style:_small,maxLines:1,overflow:TextOverflow.ellipsis),
                  ])),Icon(r.to==null?Icons.radio_button_unchecked:Icons.circle,size:8,color:tone(r.core))])))),
          ])),
          Expanded(flex:3,child:CustomPaint(size:Size(double.infinity,height),painter:_Wires(paths,active))),
          Expanded(flex:3,child:Column(children:[
            for(final (j,t) in terms.indexed) SizedBox(height:step,child:Center(
              child:InkWell(key:ValueKey('box-contact-${t.id}'),onTap:()=>pick(j),
                child:AnimatedContainer(duration:_time,height:38,alignment:Alignment.center,
                  decoration:BoxDecoration(color:active==j?_amber:const Color(0xff3e3a34),
                    borderRadius:BorderRadius.circular(7),border:Border.all(color:Colors.white24)),
                  child:FittedBox(fit:BoxFit.scaleDown,child:Text(t.mark.isEmpty?'X${all.indexOf(t)+1}':t.mark,
                    style:_bold.copyWith(color:active==j?Colors.black:Colors.white,fontSize:12))))))),
          ])),
        ])),
        ],
      ]));
  }
}
class _Wires extends CustomPainter{
  _Wires(this.paths,this.active);
  final List<({double y,double end,Color color,int id})> paths;
  final int active;
  @override
  void paint(Canvas canvas,Size size){
    for(final r in [...paths.where((r)=>r.id!=active),...paths.where((r)=>r.id==active)]){
      final path=Path()..moveTo(0,r.y)..cubicTo(size.width*.46,r.y,size.width*.54,r.end,size.width,r.end);
      final pen=Paint()..style=PaintingStyle.stroke..strokeWidth=5..color=const Color(0xff1e1c1b);
      canvas.drawPath(path,pen);
      canvas.drawPath(path,pen..strokeWidth=active==r.id?3:1.8
        ..color=r.color.withValues(alpha:active<0||r.id==active?1:.14));
    }
  }
  @override
  bool shouldRepaint(_Wires old)=>true;
}

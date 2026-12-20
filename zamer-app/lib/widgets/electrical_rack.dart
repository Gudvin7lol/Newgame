import 'package:flutter/material.dart';
import '../services/electrical_p36.dart';
import 'package:flutter/services.dart';
import '../services/electrical_din_layout.dart';
import '../services/electrical_schemes.dart';
import '../models/models.dart';
import '../models/electrical_network.dart';
import 'electrical_interactive.dart';

class RackSession {
  RackSession(FloorPlan floor):din=ElectricalDinLayout(floor),plan=PanelPlan(floor);
  final ElectricalDinLayout din;
  final PanelPlan plan;
  final off=<int>{};
  bool changed=false;
  String? issue;
  int? selected;
  bool active(int i){
    if(off.contains(i))return false;
    for(final (n,h) in din.heads.indexed){
      if(!off.contains(-3-n))continue;
      if(h.line==null)return false;
      if(i>=0 && plan.shared(i)==h.name)return false;
    }
    return true;
  }
  final disabledMasters=<String>{};
  late final masterLamps={for(final p in din.floor.electricalPoints)
    if(din.floor.electricalDesignDraft?.masters.containsKey(p.id)==true)
      p.id:din.floor.lightGroups.where((g)=>MasterLight.targets(din.floor,p.id).contains(g.id)).expand((g)=>g.lightIds).toSet()};
  Set<String> get blocked=>{for(final id in disabledMasters)...?masterLamps[id]};
  Set<String> get cut=>{for(final (i,l) in din.lines.indexed)if(!active(i))...l.pointIds,...blocked};
  Set<String> get live=><String>{for(final (i,l) in din.lines.indexed)if(active(i))...l.pointIds}..removeAll(blocked);
  int? get focusLine{
    final i=selected;
    if(i==null)return null;
    return i>=0?i:din.heads[-3-i].line;
  }
  Set<int> get affected{
    final i=selected;
    if(i==null)return {};
    if(i>=0)return {i};
    final head=din.heads[-3-i];
    return {for(var k=0;k<din.lines.length;k++)if(head.line==null||plan.shared(k)==head.name)k};
  }
  Set<String> get circuits{
    final lines={for(final i in affected)din.lines[i].id};
    return {for(final c in din.floor.electricalNetwork?.circuits??const <ElectricalCircuitRecord>[])
      if(lines.contains(c.generatedLineId))c.id};
  }
  void locate(String id){
    final i=din.lines.indexWhere((l)=>l.pointIds.contains(id));
    if(i>=0)selected=i;
  }
  void toggle(int i){
    selected=i;
    if(!off.add(i))off.remove(i);
  }
  void move(int i,int r,int slot){
    if(i<0 || din.fixed(i))return;
    try{
      din.move(i,r,slot);
      changed=true;
      issue=null;
      selected=i;
    }on FormatException catch(e){issue=e.message;}
  }
  String title(int i)=>i>=0?'C${i+1} · ${din.title(i)}':
    din.heads[-3-i].line==null?'Ввод':'УЗО · ${din.heads[-3-i].name}';
}

class RackTray extends StatelessWidget{
  const RackTray(this.session,{super.key,required this.refresh,required this.save});
  final RackSession session;
  final VoidCallback refresh,save;
  static const gold=Color(0xffffcd99);
  @override
  Widget build(BuildContext context){
    final s=session,d=s.din;
    final motion=MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:240);
    const unit=54.0;
    Widget device(int i){
      final on=!s.off.contains(i),live=s.active(i);
      final head=i<0?d.heads[-3-i]:null;
      final label=head==null?'C${i+1}':head.line==null?'Ввод':head.name;
      final color=live?const Color(0xff136955):const Color(0xffa14335);
      final model=head==null?s.plan.label(i):rating(head.amps,' А');
      final body=Semantics(button:true,toggled:on,label:s.title(i),child:GestureDetector(
        key:ValueKey('lever-$i'),onTap:(){HapticFeedback.selectionClick();s.toggle(i);refresh();},
        child:AnimatedContainer(duration:motion,margin:const EdgeInsets.symmetric(horizontal:1),
          padding:const EdgeInsets.symmetric(vertical:4,horizontal:3),
          decoration:BoxDecoration(gradient:const LinearGradient(begin:Alignment.topLeft,end:Alignment.bottomRight,
            colors:[Color(0xffedeae0),Color(0xffc7c7c0)]),borderRadius:BorderRadius.circular(5),
            border:Border.all(width:2,color:s.selected==i?gold:Colors.transparent)),
          child:Column(children:[
            FittedBox(child:Text(label,style:const TextStyle(color:Colors.black87,fontSize:12,fontWeight:FontWeight.w800))),
            Container(height:3,color:color,margin:const EdgeInsets.symmetric(vertical:3)),
            Expanded(child:Container(decoration:BoxDecoration(color:const Color(0xff353739),borderRadius:BorderRadius.circular(4)),
              child:AnimatedAlign(duration:motion,curve:Curves.easeOutCubic,alignment:on?Alignment.topCenter:Alignment.bottomCenter,
                child:Container(height:21,alignment:Alignment.center,decoration:BoxDecoration(color:color,
                  borderRadius:BorderRadius.circular(4),border:Border.all(color:Colors.white38)),
                  child:Text(on?'I':'O',style:const TextStyle(color:Colors.white,fontSize:11,fontWeight:FontWeight.bold)))))),
            SizedBox(height:18,child:FittedBox(child:Text(model,style:const TextStyle(fontWeight:FontWeight.w700,color:Colors.black87)))),
          ]))));
      final animated=TweenAnimationBuilder<double>(
        duration:motion==Duration.zero?Duration.zero:const Duration(milliseconds:560),
        tween:Tween(begin:0,end:1),builder:(_,v,w){
          final start=((i+3)%10)*.042;
          final phase=Curves.easeOutCubic.transform(((v-start)/(1-start)).clamp(0.0,1.0).toDouble());
          return Opacity(opacity:phase,child:Transform.translate(offset:Offset(0,-18*(1-phase)),child:w));
        },child:body);
      if(i<0||d.fixed(i))return animated;
      return LongPressDraggable<int>(data:i,feedback:Material(color:gold,borderRadius:BorderRadius.circular(8),
        child:Padding(padding:const EdgeInsets.all(14),child:Text(label,style:const TextStyle(color:Colors.black)))),
        childWhenDragging:Opacity(opacity:.25,child:body),child:animated);
    }
    Widget row(int r)=>SingleChildScrollView(scrollDirection:Axis.horizontal,child:SizedBox(
      width:d.cabinet.columns*unit,height:110,child:Stack(children:[
        Positioned(left:0,right:0,top:39,child:Container(height:33,color:Colors.white24)),
        for(final (c,i) in d.slots[r].indexed)
          if(i==null||i==-1||c==0||d.slots[r][c-1]!=i)
            AnimatedPositioned(key:ValueKey('slot-$r-${i==null||i==-1?"p$c":i}'),duration:motion,
              top:4,bottom:4,left:c*unit,width:unit*(i==null||i==-1?1:i<0?d.heads[-3-i].width:d.width(i)),
              child:DragTarget<int>(onWillAcceptWithDetails:(_)=>i==null||i>=0,
                onAcceptWithDetails:(v){s.move(v.data,r,c);refresh();},
                builder:(ctx,over,rejected)=>ColoredBox(color:over.isEmpty?Colors.transparent:gold,
                  child:i==null||i==-1?Center(child:Text(i==null?'${c+1}':'Рез.',style:const TextStyle(fontSize:11))):device(i)))),
      ])));
    final selected=s.selected;
    final target=s.focusLine;
    final shared=target==null?null:s.plan.shared(target);
    final input=d.heads.indexWhere((h)=>h.line==null);
    final rcd=d.heads.indexWhere((h)=>h.line!=null && h.name==shared);
    Widget link(String text,bool live){
      final color=live?const Color(0xff9ee4c5):const Color(0xffff9986);
      return AnimatedContainer(duration:motion,padding:const EdgeInsets.symmetric(horizontal:10,vertical:5),
        decoration:BoxDecoration(borderRadius:BorderRadius.circular(9),color:color.withValues(alpha:.12),
          border:Border.all(color:color.withValues(alpha:.5))),
        child:Text(text,style:TextStyle(color:color,fontWeight:FontWeight.w600,fontSize:12)));
    }
    const arrow=Icon(Icons.arrow_forward_rounded,color:Colors.white54,size:17);
    return Material(color:const Color(0xff24211f),child:Padding(padding:const EdgeInsets.all(10),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text(selected==null?'Нажми точку или рычаг. Удерживай для переноса.':
          '${s.title(selected)} · ${s.active(selected)?"вкл.":"откл."}',maxLines:1,overflow:TextOverflow.ellipsis),
        if(selected!=null)SoftEntry(key:ValueKey('supply-path-$selected'),child:Padding(
          padding:const EdgeInsets.only(top:6),child:FittedBox(alignment:Alignment.centerLeft,fit:BoxFit.scaleDown,
            child:Row(children:[
              link(input<0?'Ввод · ?':'Ввод',input<0||s.active(-3-input)),
              if(rcd>=0)...[arrow,link('УЗО $shared',s.active(-3-rcd))],
              arrow,
              if(selected>=0)link('C${selected+1} · ${s.plan.label(selected)}',s.active(selected))
              else link('Групп · ${s.affected.length}',s.active(selected)),
              arrow,
              link('Точек · ${s.affected.fold<int>(0,(n,i)=>n+d.lines[i].pointIds.length)}',s.affected.any(s.active)),
            ])))),
        if(s.masterLamps.isNotEmpty)SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          for(final e in s.masterLamps.entries)FilterChip(key:ValueKey('rack-master-${e.key}'),
            avatar:const Icon(Icons.power_settings_new,size:16),selected:!s.disabledMasters.contains(e.key),
            label:Text('Мастер · ${s.plan.names.point(e.key)} · ${s.disabledMasters.contains(e.key)?"выкл.":"вкл."}'),
            onSelected:e.value.isEmpty?null:(v){if(v){s.disabledMasters.remove(e.key);}else{s.disabledMasters.add(e.key);}refresh();}),
        ])),
        SizedBox(height:d.rows==1?110:156,child:ListView(children:[for(var r=0;r<d.rows;r++)
          SoftEntry(key:ValueKey('rail-$r'),child:row(r))])),
        Text(s.issue??'Модель групп · отключено точек ${s.cut.length}. Положения рычагов не сохраняются.',
          style:TextStyle(fontSize:12,color:s.issue==null?Colors.white70:Colors.orangeAccent)),
        Row(children:[
          TextButton(onPressed:(){s.off.clear();s.disabledMasters.clear();refresh();},child:const Text('Включить всё')),
          const Spacer(),
          if(s.changed)FilledButton(onPressed:d.complete?save:null,child:const Text('Сохранить места')),
        ]),
      ])));
  }
}

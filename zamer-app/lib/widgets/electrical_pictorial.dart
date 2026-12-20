import 'package:flutter/material.dart';
import '../models/electrical_design_draft.dart';
import '../services/electrical_schemes.dart';

const _gold=Color(0xffffcd92),_teal=Color(0xff86d9c9),_soft=Color(0xffc7c3bb);
const _small=TextStyle(color:_soft,fontSize:12,height:1.3);
Duration _time(BuildContext c)=>MediaQuery.disableAnimationsOf(c)?Duration.zero:const Duration(milliseconds:260);

/// Conceptual devices. Positions on this strip show membership in a branch,
/// never physical terminal assignments, conductor colours or DIN slot widths.
class ModuleFace extends StatelessWidget{
  const ModuleFace({super.key,required this.differential,this.missing=false,this.mark=''});
  final bool differential,missing;
  final String mark;
  @override
  Widget build(BuildContext context)=>AspectRatio(aspectRatio:.61,child:CustomPaint(
    painter:_DevicePaint(differential,missing),child:mark.isEmpty?null:Align(
      alignment:const Alignment(0,-.43),child:FractionallySizedBox(widthFactor:.78,
        child:FittedBox(fit:BoxFit.scaleDown,child:Text(mark,style:TextStyle(fontSize:11,
          fontWeight:FontWeight.w900,color:missing?_soft:const Color(0xff2e3332))))))));
}
class _DevicePaint extends CustomPainter{
  const _DevicePaint(this.diff,this.missing);
  final bool diff,missing;
  @override
  void paint(Canvas c,Size s){
    c.scale(s.width/60,s.height/100);
    final p=Paint();
    void box(double x,double y,double w,double h,Color color,[double r=2]){
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x,y,w,h),Radius.circular(r)),p..color=color);
    }
    void dot(double x,double y,double r,Color color)=>c.drawCircle(Offset(x,y),r,p..color=color);
    const edge=Color(0xffb3b4af),ink=Color(0xff2e3031);
    final tint=diff?const Color(0xff197969):const Color(0xff505861);
    if(missing){
      box(2,2,56,96,const Color(0xff393736),6);
      for(double y=8;y<94;y+=10){box(2,y,1,6,Colors.white38);box(57,y,1,6,Colors.white38);}
      box(19,60,22,2,_soft);box(29,50,2,22,_soft);
      return;
    }
    box(1,2,58,98,Colors.black54,5);
    box(2,0,56,97,edge,4);
    box(4,1,52,94,const Color(0xffd5d5ce),4);
    for(final y in [10.0,87.0]){
      dot(30,y,7,edge);dot(30,y,5.6,ink);dot(30,y,4.2,const Color(0xff939697));
      c.drawLine(Offset(27,y-2),Offset(33,y+2),p..color=ink..strokeWidth=1.5);
    }
    box(0,19,60,60,edge,3);box(1,18,58,58,const Color(0xfff0efe8),3);
    box(5,21,50,4,tint,1);
    box(7,40,46,27,const Color(0xffaaa9a1),3);
    box(8,41,44,25,ink,3);
    box(10,44,diff?24:40,18,tint,2);
    for(double y=48;y<=56;y+=4){box(13,y,diff?18:34,1,Colors.white24,0);}
    if(diff){dot(43,53,6,_gold);box(40,50,6,1,ink);box(42.5,50,1,7,ink);}
    box(7,70,21,2,edge);box(33,70,18,2,edge);
  }
  @override
  bool shouldRepaint(_DevicePaint old)=>old.diff!=diff||old.missing!=missing;
}

class SupplyStrip extends StatefulWidget{
  const SupplyStrip({super.key,required this.plan,required this.index,required this.supply,
    required this.edit,required this.slot});
  final PanelPlan plan;
  final int index;
  final String? slot;
  final VoidCallback supply,edit;
  @override
  State<SupplyStrip> createState()=>_SupplyStripState();
}
class _SupplyStripState extends State<SupplyStrip>{
  int selected=-1;
  @override
  Widget build(BuildContext context){
    final p=widget.plan,i=widget.index,m=p.device(i),shared=p.shared(i);
    final diff=m?.protection==ElectricalProtection.rcbo;
    final stages=[
      (title:'Ввод',mark:rating(p.supply.inputBreakerAmps,' А'),missing:p.supply.inputBreakerAmps==null,
        detail:'Питание всего щита. Номинал берётся из документов.',test:false),
      if(shared!=null)(title:'УЗО',mark:rating(m?.rcdRatedAmps,' А'),missing:m?.rcdRatedAmps==null,
        detail:'${PanelPlan.differential(m!)} · группы ${p.branches["rcd:$shared"]?.map((j)=>"C${j+1}").join(", ")??"—"}',test:true),
      (title:diff?'Дифавтомат':'Автомат',mark:p.label(i),missing:m?.breakerAmps==null,
        detail:[if(diff)PanelPlan.differential(m!),if(widget.slot!=null)widget.slot!,
          if(p.stale(i))'Группа изменилась. Проверь параметры.' else if(m?.breakerAmps==null)'Задать номинал' else 'Изменить параметры C${i+1}'].join(' · '),test:diff),
    ];
    final active=selected<0||selected>=stages.length?stages.length-1:selected;
    final device=stages[active];
    return Container(padding:const EdgeInsets.fromLTRB(10,12,10,6),
      decoration:BoxDecoration(color:const Color(0xff1d1e20),borderRadius:BorderRadius.circular(20),
        border:Border.all(color:Colors.white12)),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        if(shared!=null)Text('Общее УЗО · $shared',style:_small),
        const Text('Выбери аппарат',style:TextStyle(fontWeight:FontWeight.w700)),
        const SizedBox(height:8),
        Stack(children:[
          Positioned.fill(child:CustomPaint(painter:_SupplyRail(stages.length,active))),
          Row(children:[for(final (j,stage) in stages.indexed)Expanded(child:Semantics(button:true,
            selected:active==j,label:'${stage.title} · ${stage.mark}',child:GestureDetector(
              key:ValueKey('supply-stage-$j'),behavior:HitTestBehavior.opaque,onTap:()=>setState(()=>selected=j),
              child:Column(children:[
                const SizedBox(height:19),
                AnimatedScale(duration:_time(context),scale:active==j?1:.9,child:SizedBox(height:96,
                  child:ModuleFace(differential:stage.test,missing:stage.missing,mark:stage.missing?'?':stage.mark))),
                const SizedBox(height:6),
                FittedBox(fit:BoxFit.scaleDown,child:Text(stage.title,style:TextStyle(fontWeight:FontWeight.bold,fontSize:13,
                  color:active==j?_gold:_soft))),
                FittedBox(fit:BoxFit.scaleDown,child:Text(stage.missing?(j==stages.length-1?stage.mark:'Не задан'):stage.mark,style:_small)),
              ]))))]),
        ]),
        const SizedBox(height:10),
        AnimatedSize(duration:_time(context),child:Material(color:const Color(0xff303030),borderRadius:BorderRadius.circular(12),
          child:InkWell(key:const ValueKey('supply-configure'),onTap:active==0?widget.supply:widget.edit,
            child:Padding(padding:const EdgeInsets.all(10),child:Row(children:[
              Expanded(child:Text(device.detail,style:_small)),
              const SizedBox(width:8),const Icon(Icons.tune_rounded,color:_gold,size:20),
            ]))))),
        const Padding(padding:EdgeInsets.only(top:6),child:Text('Показаны связи устройств без номеров клемм',style:_small)),
      ]));
  }
}
class _SupplyRail extends CustomPainter{
  const _SupplyRail(this.count,this.active);
  final int count,active;
  @override
  void paint(Canvas c,Size size){
    final span=size.width/count;
    final p=Paint()..strokeWidth=2..strokeCap=StrokeCap.round..style=PaintingStyle.stroke;
    c.drawRect(Rect.fromLTWH(0,57,size.width,26),Paint()..color=const Color(0xff4a4b4c));
    for(final y in [59.0,81.0]){
      c.drawLine(Offset(0,y),Offset(size.width,y),p..color=Colors.white24);
    }
    for(var i=1;i<count;i++){
      final x=span*(i-.5),y=x+span;
      c.drawPath(Path()..moveTo(x,31)..lineTo(x,12)..quadraticBezierTo(x,6,x+6,6)
        ..lineTo(y-6,6)..quadraticBezierTo(y,6,y,12)..lineTo(y,31),p..color=i<=active?_gold:_teal);
      c.drawPath(Path()..moveTo(x+span/2-3,2)..lineTo(x+span/2+2,6)..lineTo(x+span/2-3,10),p);
    }
  }
  @override
  bool shouldRepaint(_SupplyRail old)=>old.count!=count||old.active!=active;
}

typedef ContactView=({String id,String title,String core,String note,Color color,bool found});
class ContactBlock extends StatefulWidget{
  const ContactBlock({super.key,required this.tag,required this.name,required this.rows});
  final String tag,name;
  final List<ContactView> rows;
  @override
  State<ContactBlock> createState()=>_ContactBlockState();
}
class _ContactBlockState extends State<ContactBlock>{
  String? focus;
  @override
  Widget build(BuildContext context){
    final list=widget.rows;
    final pick=list.where((r)=>r.id==focus).firstOrNull;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Text(widget.name,style:const TextStyle(fontSize:16,fontWeight:FontWeight.w700)),
      Text('${widget.tag}   ·   Жил в соединении ${list.length}',style:_small),
      const SizedBox(height:10),
      for(final (i,row) in list.indexed)
        Semantics(button:true,selected:pick==row,child:GestureDetector(
          behavior:HitTestBehavior.opaque,key:ValueKey('member-${row.id}'),
          onTap:()=>setState(()=>focus=pick==row?null:row.id),
          child:ConstrainedBox(constraints:const BoxConstraints(minHeight:70),child:Stack(alignment:Alignment.centerLeft,children:[
            Positioned.fill(child:CustomPaint(painter:_ContactPaint(row.color,i==0,i==list.length-1,pick==row,row.found))),
            Padding(padding:const EdgeInsets.fromLTRB(0,3,95,3),child:AnimatedContainer(
              duration:_time(context),width:double.infinity,padding:const EdgeInsets.all(9),
              decoration:BoxDecoration(color:pick==row?const Color(0xff41382e):const Color(0xff292929),
                borderRadius:BorderRadius.circular(12),border:Border.all(color:pick==row?_gold:Colors.white12)),
              child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(row.core,style:TextStyle(color:row.color,fontSize:12,fontWeight:FontWeight.bold)),
                Text(row.title,style:const TextStyle(fontSize:13,height:1.28)),
              ]))),
          ])))),
      const SizedBox(height:8),
      AnimatedSize(duration:_time(context),alignment:Alignment.topLeft,child:Text(
        pick==null?'Нажми на жилу, чтобы увидеть маркировку. Цвет обозначает роль в проекте.':
          '${pick.core}   /   ${pick.note}',style:_small.copyWith(color:pick==null?_soft:_gold))),
      if(list.any((r)=>!r.found))const Text('Отсутствует жила. Проверь состав соединения.',style:TextStyle(color:Colors.orangeAccent)),
    ]);
  }
}

class _ContactPaint extends CustomPainter{
  const _ContactPaint(this.tone,this.first,this.last,this.focus,this.found);
  final Color tone;
  final bool first,last,focus,found;
  @override
  void paint(Canvas canvas,Size size){
    canvas.translate(size.width-94,0);
    final y=size.height/2;
    final paint=Paint();
    void rect(double x,double top,double w,double h,Color color,[double r=0]){
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x,top,w,h),Radius.circular(r)),paint..color=color);
    }
    void dot(double x,double radius,Color color)=>canvas.drawCircle(Offset(x,y),radius,paint..color=color);
    final shell=RRect.fromRectAndCorners(Rect.fromLTWH(41,0,50,size.height),
      topLeft:Radius.circular(first?9:0),topRight:Radius.circular(first?9:0),
      bottomRight:Radius.circular(last?9:0),bottomLeft:Radius.circular(last?9:0));
    canvas.drawRRect(shell,paint..color=const Color(0xffc7c5bc));
    rect(80,first?y:0,6,(first?0:y)+(last?0:y),const Color(0xffb16e39));
    rect(59,y-3,24,6,const Color(0xffb16e39));
    if(!first)rect(44,0,33,1,const Color(0xff959690));
    rect(46,y-20,31,40,const Color(0xff727575),6);
    rect(47,y-19,28,37,focus?_gold:const Color(0xffed903f),5);
    for(final d in [-12.0,12.0])rect(51,y+d,20,1.2,const Color(0xffa55f25));
    dot(59,10,const Color(0xff302d29));
    dot(59,6,const Color(0xffac7445));
    if(found){
      rect(28,y-3,31,6,const Color(0xffd18a56),2);
      rect(29,y-2,30,1.5,const Color(0xffffd6a5));
      rect(-6,y-6,40,12,const Color(0xff131517),5);
      rect(-6,y-5,39,10,tone,4);
      rect(-5,y-3,35,2,Colors.white38,1);
      if(focus)dot(59,4,Colors.white);
    }else{
      for(var x=2.0;x<37;x+=8)rect(x,y-1,4,2,Colors.redAccent);
    }
  }
  @override
  bool shouldRepaint(_ContactPaint old)=>old.focus!=focus||old.tone!=tone||old.first!=first||old.last!=last||old.found!=found;
}

import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/electrical_network.dart';

const _amber=Color(0xffffc58a);
class _Finish{
  _Finish(this.c);
  final Canvas c;
  void bevel(double x,double y,double w,double h,double r,List<int> colors,{bool side=false}){
    final rect=Rect.fromLTWH(x,y,w,h);
    c.drawRRect(RRect.fromRectAndRadius(rect,Radius.circular(r)),Paint()..shader=LinearGradient(
      begin:side?Alignment.centerLeft:Alignment.topCenter,end:side?Alignment.centerRight:Alignment.bottomCenter,
      colors:colors.map((e)=>Color(e)).toList()).createShader(rect));
  }
  void edge(Rect rect,double r,Color color,double width,[double blur=0]){
    final p=Paint()..style=PaintingStyle.stroke..strokeWidth=width..color=color;
    if(blur>0)p.maskFilter=MaskFilter.blur(BlurStyle.normal,blur);
    c.drawRRect(RRect.fromRectAndRadius(rect,Radius.circular(r)),p);
  }
  void screw(double x,double y){
    bevel(x-4,y-4,8,8,4,[0xff231e19,0xff443b34,0xfff9e8cf]);
    bevel(x-3,y-3,6,6,3,[0xfff1debe,0xff7c7062,0xff50463c]);
    final p=Paint()..color=const Color(0xff302a25)..strokeWidth=1.2;
    c.drawLine(Offset(x-2,y),Offset(x+2,y),p);
    c.drawLine(Offset(x,y-2),Offset(x,y+2),p);
  }
}
class DeviceSkin extends CustomPainter{
  const DeviceSkin(this.empty,this.km,this.progress,this.span,this.label,this.diff,this.pending);
  final bool empty,km,diff,pending;
  final int span;
  final double progress;
  final String label;
  @override
  void paint(Canvas c,Size s){
    final w=s.width,f=_Finish(c);
    if(empty){c.drawCircle(Offset(w/2,50),2,Paint()..color=Colors.black54);return;}
    final rect=Rect.fromLTWH(.6,1,w-1.2,96);
    f.bevel(0,3,w,97,4,[0xff211d18,0xff110e0c]);
    f.bevel(.6,1,w-1.2,96,3,[0xffffefdc,0xffc7bcb1,0xffa89d92,0xffe6d8c8,0xff73695e]);
    for(int n=0;n<span;n++){
      final x=w*(n+.5)/span;
      f.screw(x,10);f.screw(x,87);
    }
    f.bevel(0,18,w,61,2,[0xffa3998c,0xff756b60,0xff322c27]);
    f.bevel(.5,18,w-1,57,2,km?[0xffeafffa,0xffadcabf,0xff87a298]:[0xfffff8ee,0xffe9ded1,0xffd5c9ba,0xffc3b9ab]);
    f.edge(Rect.fromLTWH(1,19,w-2,55),2,Colors.white54,.6);
    final x=diff&&w>34?17.0:3.0;
    f.bevel(x,37,w-x-3,26,2,[0xff221c18,0xff4b433b,0xff847a6e]);
    final y=40+progress*4;
    f.bevel(x+.6,y+2,w-x-4,16,2,[0xff000000,0xff32281f]);
    f.bevel(x+.6,y,w-x-4,16,2,progress>.45?[0xffffdfae,0xffdc742b,0xfffda253,0xffffc68e,0xffbb5318]:
      [0xff8a8380,0xff252222,0xff191817,0xff484340,0xff635e5b,0xff282522]);
    if(diff&&w>34){
      f.bevel(3,43,11,13,2,[0xff8f8475,0xffe9dac4,0xffc6b8a5]);
      c.drawLine(const Offset(6,47),const Offset(11,47),Paint()..color=Colors.black87);
      c.drawLine(const Offset(8.5,47),const Offset(8.5,52),Paint()..color=Colors.black87);
    }
    f.bevel(w/2-4,67,8,3,1,pending?[0xff995429,0xfff5aa55]:[0xff332d27,0xff827970]);
    if(progress>0){
      f.edge(rect,3,_amber.withValues(alpha:progress),3,5);
      f.edge(rect,3,const Color(0xffffd6a8).withValues(alpha:progress),1.6);
    }
  }
  @override
  bool shouldRepaint(DeviceSkin old)=>true;
}

class StudioBox extends StatefulWidget{
  const StudioBox({super.key,required this.terms,required this.cables,required this.selected,required this.choose,required this.number,required this.tone});
  final String Function(ElectricalCableRecord) number;
  final List<ElectricalTerminalRecord> terms;
  final List<ElectricalCableRecord> cables;
  final ElectricalTerminalRecord? selected;
  final ValueChanged<ElectricalTerminalRecord> choose;
  final Color Function(ElectricalCableCore) tone;
  @override
  State<StudioBox> createState()=>_StudioBoxState();
}
class _StudioBoxState extends State<StudioBox>{
  bool isolate=false;
  int page=0;
  @override
  Widget build(BuildContext context){
    final all=widget.terms,selected=widget.selected;
    if(all.isEmpty)return const SizedBox.shrink();
    final only=isolate&&selected!=null;
    final start=selected==null?math.min(page,(all.length-1)~/3)*3:all.indexOf(selected)~/3*3;
    final shown=only?[selected]:all.skip(start).take(3).toList();
    final colors=[for(final t in shown)[for(final r in t.members)widget.cables.where((c)=>c.id==r.cableId)
      .expand((c)=>c.cores).where((w)=>w.id==r.coreId).map(widget.tone).firstOrNull]];
    final entries=widget.cables.where((c)=>shown.any((t)=>t.members.any((r)=>r.cableId==c.id))).toList();
    final ports=[for(final t in shown)[for(final r in t.members)entries.indexWhere((c)=>c.id==r.cableId)]];
    final active=shown.indexWhere((e)=>e==selected);
    final motion=MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:540);
    return Column(children:[
      AspectRatio(aspectRatio:MediaQuery.sizeOf(context).height<=660?1.78:1.26,child:RepaintBoundary(child:TweenAnimationBuilder<double>(
        key:ValueKey((selected?.id,only,start)),duration:motion,tween:Tween(begin:0.0,end:1.0),curve:Curves.easeOutCubic,
        builder:(context,v,child)=>CustomPaint(painter:_Enclosure(colors,active,v,ports,entries.length),child:child),
        child:Row(children:[for(final (i,t) in shown.indexed)Expanded(child:Semantics(button:true,selected:t==selected,
          child:GestureDetector(key:ValueKey('connector-${t.id}'),behavior:HitTestBehavior.opaque,
            onTap:()=>widget.choose(t),child:Align(alignment:const Alignment(0,-.55),
              child:Container(padding:const EdgeInsets.symmetric(horizontal:8,vertical:3),
                decoration:BoxDecoration(color:active==i?_amber:const Color(0xff38312c),borderRadius:BorderRadius.circular(9)),
                child:Text(t.mark.isEmpty?'X${all.indexOf(t)+1}':t.mark.split('·').first.trim(),maxLines:1,overflow:TextOverflow.ellipsis,
                  style:TextStyle(color:i==active?Colors.black:Colors.white,fontSize:12,fontWeight:FontWeight.bold)))))))])))),
      if(entries.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(horizontal:10),child:Row(children:[
        for(final e in entries)Expanded(child:Center(child:FittedBox(fit:BoxFit.scaleDown,
          child:Text(widget.number(e),style:TextStyle(fontSize:11,color:selected?.members.any((m)=>m.cableId==e.id)==true?_amber:Colors.white60))))),
      ])),
      if(selected==null&&all.length>3)Row(mainAxisAlignment:MainAxisAlignment.center,children:[
        IconButton(tooltip:'Назад',onPressed:start==0?null:()=>setState(()=>page=start~/3-1),icon:const Icon(Icons.chevron_left)),
        Text('${start+1}–${start+shown.length} из ${all.length}'),
        IconButton(tooltip:'Дальше',onPressed:start+3>=all.length?null:()=>setState(()=>page=start~/3+1),icon:const Icon(Icons.chevron_right)),
      ]),
      if(selected!=null)TextButton.icon(key:const ValueKey('isolate-contact'),onPressed:()=>setState(()=>isolate=!isolate),
        icon:Icon(only?Icons.visibility_off_outlined:Icons.visibility_outlined),label:Text(only?'Соседние клеммы':'Только выбранное')),
      const Text('Цвет и изгиб жил условные',style:TextStyle(color:Colors.white60,fontSize:11)),
    ]);
  }
}

class _Enclosure extends CustomPainter{
  const _Enclosure(this.colors,this.active,this.v,this.ports,this.count);
  final List<List<int>> ports;
  final int count;
  final List<List<Color?>> colors;
  final int active;
  final double v;
  @override
  void paint(Canvas c,Size size){
    c.scale(size.width/320,size.height/254);
    final f=_Finish(c);
    f.bevel(3,6,314,242,38,[0xff766c63,0xff2a2520,0xff141210,0xff645b53]);
    f.bevel(9,12,302,230,33,[0xff181411,0xff453d35,0xff282320]);
    f.edge(const Rect.fromLTWH(13,16,294,222),30,Colors.black54,6,6);
    for(final x in [28.0,292.0])for(final y in [29.0,225.0])f.screw(x,y);
    final step=320/colors.length;
    final stride=300/math.max(1,count);
    final totals=List.generate(count,(k)=>ports.expand((row)=>row).where((i)=>i==k).length);

    final order=[for(final pair in colors.indexed)if(pair.$1!=active)pair,if(active>=0)(active,colors[active])];
    for(final (i,cores) in order){
      final x=(i+.5)*step,hot=i==active;
      final n=math.max(1,cores.length);
      final wide=math.min(step-27,math.max(54.0,n*23.0)),pitch=(wide-8)/n;
      final left=x-wide/2;
      for(final (j,color) in cores.indexed){
        if(color==null)continue;
        final k=ports[i][j];
        if(k<0)continue;
        final pitchIn=math.min(10.0,stride*.76/totals[k]);
        final a=10+(k+.5)*stride+(ports.take(i).expand((e)=>e).followedBy(ports[i].take(j)).where((e)=>e==k).length-(totals[k]-1)/2)*pitchIn,b=left+4+pitch*(j+.5);
        final bend=188.0+9*i;
        final path=Path()..moveTo(a,242)..cubicTo(a,bend,b,bend,b,158);
        final width=math.min(pitchIn*.83,math.min(8.0,pitch*.78));
        void wire(Color shade,double w,double offset,[Path? part]){
          c.save();c.translate(offset,0);c.drawPath(part??path,Paint()..style=PaintingStyle.stroke..strokeCap=StrokeCap.round..strokeWidth=w..color=shade);c.restore();
        }
        wire(Colors.black54,width+2,1);
        wire(Color.lerp(const Color(0xff706960),color,(active<0||hot) ? 0.84 : 0.18)!,width,0);
        wire(Colors.white30,width*.25,-width*.18);
        if(hot){
          final m=path.computeMetrics().first;
          wire(_amber,width*.55,0,m.extractPath(0,m.length*v));
          wire(Colors.white,width*.18,0,m.extractPath(0,m.length*v));
        }
      }
    }
    for(int k=0;k<count;k++){
      final x=10+(k+.5)*stride,gland=math.min(stride*.88,math.max(29.0,totals[k]*10.0+8));
      f.bevel(x-gland/2,227,gland,26,4,[0xff2d2824,0xff9a8f81,0xff564f48,0xff211d19],side:true);
      for(double dx=3;dx<gland-1;dx+=3)f.bevel(x-gland/2+dx,231,1,16,0,[0x80ffffff,0x55ffffff]);
    }
    for(final (i,cores) in colors.indexed){
      final x=(i+.5)*step,hot=i==active;
      final n=math.max(1,cores.length);
      final wide=math.min(step-27,math.max(54.0,n*23.0)),pitch=(wide-8)/n;
      final left=x-wide/2;
      final frame=Rect.fromLTWH(left,87,wide,77);
      f.bevel(left,88,wide,80,8,[0xff4f4741,0xff120f0c]);
      f.bevel(left,87,wide,77,7,[0xffefe3d5,0xff96897d,0xff534a43,0xffb3a394,0xff49413a]);
      f.edge(frame,7,Colors.white54,1);
      for(int j=0;j<n;j++){
        final a=left+4+j*pitch;
        f.bevel(a,93,pitch*.94,64,3,[0xff463d36,0xffa18d76,0xff39312b]);
        f.bevel(a+pitch*.2,96,pitch*.55,12,1,[0xff594330,0xffe2b681,0xff714b2d]);
        f.bevel(a+pitch*.08,111,pitch*.8,36,2,[0xffffd193,0xfffa8524,0xffb64a0c,0xfffd9431]);
        c.drawCircle(Offset(a+pitch/2,158),math.min(4.0,pitch/3),Paint()..color=cores.isEmpty||cores[j]==null?Colors.redAccent:hot?_amber:const Color(0xff28221e));
      }
      if(hot){f.edge(frame,7,_amber,4*v,7);f.edge(frame,7,const Color(0xffffdeba),1.8);}
    }
  }
  @override
  bool shouldRepaint(_Enclosure old)=>true;
}

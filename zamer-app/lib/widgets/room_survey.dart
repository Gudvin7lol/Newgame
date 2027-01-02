import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/models.dart';
import 'package:flutter/services.dart';
import 'field_levels.dart';
import 'meter_input.dart';
import '../services/field_measure.dart';
import '../services/room_interior_dimensions_service.dart';

import '../services/survey_geometry.dart';
import '../services/geometry_service.dart';
export '../services/survey_geometry.dart' show SurveyLine;
class RoomSurvey extends StatefulWidget {
  const RoomSurvey(this.floor,this.faces,this.save,{super.key,this.initialRoom});
  final String? initialRoom;
  final FloorPlan floor;
  final List<RoomFace> faces;
  final Future<void> Function() save;
  @override State<RoomSurvey> createState()=>_SurveyState();
}
class _SurveyState extends State<RoomSurvey>{
  int room=0;
  bool levels=false,serial=false;
  @override void initState(){
    super.initState();
    room=math.max(0,widget.faces.indexWhere((e)=>e.key==widget.initialRoom));
  }
  SurveyLine? selected;
  Future<void> edit(SurveyLine l)async{
    final lines=SurveyLine.lines(widget.faces[room]);
    final index=lines.indexWhere((e)=>e.key==l.key);
    final remaining=[...lines.skip(index+1),...lines.take(index<0?0:index)]
      .where((e)=>e.key!=l.key&&!widget.floor.dimensionRecords.containsKey(e.key)).toList();
    bool advance=false;
    setState(()=>selected=l);
    final old=widget.floor.dimensionRecords[l.key];
    var source=old?.source==DimensionSource.calculated?DimensionSource.manual:old?.source??DimensionSource.manual;
    var input=old?.valueMm.toString()??'';
    String? error;
    void submit(BuildContext ctx,StateSetter refresh,bool next){
      final n=readingMm(input);
      if(n==null||!n.isFinite||n<=0){refresh(()=>error='Размер от 1 мм до 100 м');return;}
      advance=next;
      Navigator.pop(ctx,n);
    }
    final value=await showDialog<double>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,refresh)=>
      AlertDialog(title:Text(l.name),scrollable:true,content:Column(mainAxisSize:MainAxisSize.min,children:[
        TextFormField(autofocus:true,initialValue:input,keyboardType:const TextInputType.numberWithOptions(decimal:true),
          textInputAction:remaining.isEmpty?TextInputAction.done:TextInputAction.next,
          onFieldSubmitted:(_)=>submit(ctx,refresh,remaining.isNotEmpty),
          decoration:InputDecoration(labelText:'Факт, мм',helperText:'План ${l.mm.round()} мм',errorText:error),onChanged:(v)=>input=v),
        DropdownButton<DimensionSource>(value:source,isExpanded:true,items:[
          for(final s in DimensionSource.values)if(s!=DimensionSource.calculated)DropdownMenuItem(value:s,child:Text(s.label))],
          onChanged:(s)=>refresh(()=>source=s!)),
        if(old!=null&&old.history.isNotEmpty)ExpansionTile(title:const Text('История'),children:[
          for(final h in old.history.reversed)Text('${h.valueMm} мм · ${h.source.label}')]),
      ]),actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
        if(remaining.isNotEmpty)TextButton(onPressed:()=>submit(ctx,refresh,true),child:const Text('Далее')),
        FilledButton(onPressed:()=>submit(ctx,refresh,false),child:const Text('Записать'))])));
    if(value==null||!mounted)return;
    setState(()=>l.record(widget.floor,value,source));
    await widget.save();
    if(advance&&mounted)await edit(remaining.first);
  }
  Future<void> reconcile(RoomFace face)async{
    try{
      final f=SurveyGeometry.preview(widget.floor,face);
      final after=GeometryService.roomFaces(f).firstWhere((a)=>a.key==face.key);
      final ok=await showDialog<bool>(context:context,builder:(c)=>AlertDialog(title:const Text('Контур по обмеру'),scrollable:true,
        content:Column(mainAxisSize:MainAxisSize.min,children:[
          SizedBox(width:250,height:190,child:CustomPaint(painter:_Outline(after.innerPolygon.map((p)=>Offset(p.x,p.y)).toList(),null))),
          Text('${face.areaM2.toStringAsFixed(2)} → ${after.areaM2.toStringAsFixed(2)} м²'),
          for(final e in interiorDegrees(after.innerPolygon).indexed)
            Text('Угол ${e.$1+1} · ${e.$2.toStringAsFixed(2)}°'),
          const Text('Сохранятся первый угол и направление первой стены. Мебель и графика останутся на месте.'),
        ]),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Применить'))]));
      if(ok!=true||!mounted)return;
      widget.floor.restoreFrom(f);
      Navigator.pop(context);
      await widget.save();
    }on StateError catch(e){
      if(mounted)await showDialog<void>(context:context,builder:(c)=>AlertDialog(content:Text(e.message),actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Понятно'))]));
    }
  }
  @override Widget build(BuildContext context){
    if(widget.faces.isEmpty)return const Padding(padding:EdgeInsets.all(32),child:Text('Сначала замкните контур комнаты с прямыми стенами'));
    final f=widget.faces[room],lines=SurveyLine.lines(f);
    if(levels)return FieldLevels(LevelMap(widget.floor,f),widget.save,()=>setState(()=>levels=false));
    if(serial)return _Continuous(widget.floor,f,lines,widget.save,()=>setState(()=>serial=false));
    final records=widget.floor.dimensionRecords;
    final points=RoomInteriorDimensionsService.forFace(f).map((e)=>Offset(e.start.x,e.start.y)).toList();
    return SizedBox(height:MediaQuery.sizeOf(context).height*.78,child:Column(children:[
      ListTile(title:const Text('Контрольный обмер'),subtitle:Text('${lines.where((l)=>records.containsKey(l.key)).length} из ${lines.length} · допуск до 5 мм'),
        trailing:IconButton(icon:const Icon(Icons.close),onPressed:()=>Navigator.pop(context))),
      if(widget.faces.length>1)SizedBox(height:48,child:ListView(scrollDirection:Axis.horizontal,children:[
        for(int i=0;i<widget.faces.length;i++)Padding(padding:const EdgeInsets.only(left:10),child:ChoiceChip(
          label:Text(widget.floor.roomMetaByKey(widget.faces[i].key)?.name??'Комната ${i+1}'),selected:i==room,
          onSelected:(_)=>setState((){room=i;selected=null;})))])),
      if(lines.isNotEmpty)SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
        FilledButton.tonal(onPressed:()=>setState(()=>serial=true),child:const Text('По порядку')),
        TextButton.icon(onPressed:()=>setState(()=>levels=true),icon:const Icon(Icons.height),label:const Text('Высоты')),
        TextButton(onPressed:()=>reconcile(f),child:const Text('Пересчитать по обмеру')),
      ])),
      if(points.length>=3)Flexible(flex:2,child:CustomPaint(size:Size.infinite,painter:_Outline(points,selected))),
      Expanded(flex:4,child:ListView(key:ValueKey(room),children:[for(final l in lines)Builder(builder:(_){
        final m=records[l.key],delta=(m?.valueMm??l.mm)-l.mm;
        return ListTile(onTap:()=>edit(l),selected:selected?.key==l.key,title:Text(l.name),
          subtitle:Text('План ${l.mm.round()} мм${m==null?"":" · ${m.source.label}"}'),
          trailing:m==null?const Icon(Icons.add):Text('${m.valueMm} мм\nΔ ${delta.toStringAsFixed(1)} мм',textAlign:TextAlign.end,
            style:TextStyle(color:delta.abs()>=5?Colors.orange:Colors.tealAccent)));
      })])),
    ]));
  }
}
class _Outline extends CustomPainter {
  _Outline(this.points,this.line);
  final List<Offset> points;
  final SurveyLine? line;
  @override void paint(Canvas c,Size s){
    final bounds=(Path()..addPolygon(points,true)).getBounds();
    if(bounds.isEmpty||s.shortestSide<52)return;
    final scale=math.min((s.width-48)/bounds.width,(s.height-48)/bounds.height);
    final p=points.map((a)=>s.center(Offset.zero)+(a-bounds.center)*scale).toList();
    final stroke=Paint()..color=const Color(0xff988b80)..strokeWidth=2..style=PaintingStyle.stroke;
    c.drawPath(Path()..addPolygon(p,true),stroke);
    if(line!=null)c.drawLine(p[line!.i],p[line!.j],stroke..color=Colors.orange..strokeWidth=4);
    for(int i=0;i<p.length;i++){
      c.drawCircle(p[i],11,Paint()..color=const Color(0xffedd0aa));
      final t=TextPainter(text:TextSpan(text:'${i+1}',style:const TextStyle(color:Colors.black,fontSize:12)),textDirection:TextDirection.ltr)..layout();
      t.paint(c,p[i]-t.size.center(Offset.zero));
    }
  }
  @override bool shouldRepaint(_Outline old)=>true;
}

class _Continuous extends StatefulWidget {
  const _Continuous(this.floor,this.face,this.lines,this.save,this.close);
  final FloorPlan floor;
  final RoomFace face;
  final List<SurveyLine> lines;
  final Future<void> Function() save;
  final VoidCallback close;
  @override State<_Continuous> createState()=>_ContinuousState();
}

class _ContinuousState extends State<_Continuous>{
  final input=TextEditingController();
  final focus=FocusNode();
  MeterUnit unit=MeterUnit.manual;
  int i=0;
  bool busy=false;
  String? error;
  bool missing(SurveyLine l)=>!widget.floor.dimensionRecords.containsKey(l.key);
  @override void initState(){
    super.initState();
    i=math.max(0,widget.lines.indexWhere(missing));
  }
  @override void dispose(){focus.dispose();input.dispose();super.dispose();}
  void jump(int index){
    input.clear();
    setState((){i=index%widget.lines.length;error=null;});
    focus.requestFocus();
  }
  Future<void> submit()async{
    if(busy)return;
    final n=readingMm(input.text,metres:unit==MeterUnit.metres);
    if(n==null){setState(()=>error='От 1 мм до 100 м');return;}
    final lines=widget.lines;
    busy=true;
    try{
      lines[i].record(widget.floor,n,unit==MeterUnit.manual?DimensionSource.manual:DimensionSource.rangefinder);
      await widget.save();
      if(!mounted)return;
      HapticFeedback.selectionClick();
      for(int k=1;k<lines.length;k++){
        if(missing(lines[(i+k)%lines.length])){jump(i+k);return;}
      }
      widget.close();
    }finally{busy=false;}
  }
  @override Widget build(BuildContext context){
    final lines=widget.lines,l=lines[i],old=widget.floor.dimensionRecords[l.key];
    final points=RoomInteriorDimensionsService.forFace(widget.face).map((e)=>Offset(e.start.x,e.start.y)).toList();
    return Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(context).bottom),
      child:SizedBox(height:MediaQuery.sizeOf(context).height*.75,child:LayoutBuilder(builder:(_,box)=>
        ListView(padding:const EdgeInsets.symmetric(horizontal:10),children:[
          Row(children:[
            IconButton(tooltip:'К обмеру',onPressed:widget.close,icon:const Icon(Icons.arrow_back)),
            Expanded(child:Text('${l.name} · ${i+1}/${lines.length}')),
            MeterButton(unit:unit,onChanged:(u){setState(()=>unit=u);jump(i);}),
          ]),
          if(box.maxHeight>230)SizedBox(height:(box.maxHeight-195).clamp(64.0,320.0).toDouble(),
            child:CustomPaint(painter:_Outline(points,l))),
          Text('План ${l.mm.round()} мм · ${old==null?"без замера":"факт ${old.valueMm} мм"}',textAlign:TextAlign.center),
          Row(children:[
            IconButton(tooltip:'Назад',onPressed:()=>jump(i-1),icon:const Icon(Icons.chevron_left)),
            Expanded(child:TextField(key:const ValueKey('survey-chain'),autofocus:true,controller:input,focusNode:focus,
              textInputAction:TextInputAction.next,onEditingComplete:(){},onSubmitted:(_)=>submit(),
              keyboardType:const TextInputType.numberWithOptions(decimal:true),
              decoration:InputDecoration(labelText:unit==MeterUnit.metres?'Факт, м':'Факт, мм',errorText:error))),
            IconButton(tooltip:'Пропустить',onPressed:()=>jump(i+1),icon:const Icon(Icons.chevron_right)),
          ]),
          FilledButton(onPressed:submit,child:const Text('Записать и дальше')),
        ]))));
  }
}

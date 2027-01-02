import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/field_measure.dart';
import '../models/models.dart';

class FieldLevels extends StatefulWidget {
  const FieldLevels(this.map,this.save,this.close,{super.key});
  final LevelMap map;
  final Future<void> Function() save;
  final VoidCallback close;
  @override State<FieldLevels> createState()=>_LevelState();
}

class _LevelState extends State<FieldLevels>{
  bool up=false;
  String thickness='0';
  int selected=0;
  LevelMap get data=>widget.map;
  Future<void> enter(int i)async{
    setState(()=>selected=i);
    final old=data.read(i,up);
    String raw=old?.toString()??'';
    String? error;
    final value=await showDialog<double>(context:context,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,refresh){
        void submit(){
          final n=readingMm(raw);
          if(n==null){refresh(()=>error='Проверьте размер в мм');return;}
          Navigator.pop(ctx,n);
        }
        return AlertDialog(scrollable:true,title:Text(data.label(i)),content:TextFormField(
          autofocus:true,initialValue:raw,
          keyboardType:const TextInputType.numberWithOptions(decimal:true),
          decoration:InputDecoration(labelText:up?'От луча вверх, мм':'От луча вниз, мм',errorText:error),
          onChanged:(v)=>raw=v,onFieldSubmitted:(_)=>submit()),
          actions:[if(old!=null)TextButton(onPressed:()=>Navigator.pop(ctx,-1.0),child:const Text('Стереть')),
            TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
            FilledButton(onPressed:submit,child:const Text('Записать'))]);
      }));
    if(value==null||!mounted)return;
    setState((){
      if(value<0){data.floor.dimensionRecords.remove(data.key(i,up));}
      else{data.put(i,up,value,DimensionSource.manual);}
    });
    HapticFeedback.selectionClick();
    await widget.save();
  }
  Future<void> setScreed(LevelResult result,RoomMeta room)async{
    final next=double.parse(result.mean.toStringAsFixed(2));
    if(next<=0)return;
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Толщина стяжки'),
      content:Text('${room.name} · ${room.materials.screedMm} → $next мм. Для сметы проверьте расход смеси и фасовку.'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Применить'))]));
    if(!mounted||ok!=true)return;
    room.materials..screedMm=next..roomScreed=true;
    await widget.save();
    if(mounted)setState((){});
  }
  @override Widget build(BuildContext context){
    final room=data.floor.roomMetaByKey(data.face.key);
    final values=data.samples(up);
    final zero=values.isEmpty?null:values.reduce(math.min);
    final high=values.isEmpty?null:values.reduce(math.max);
    final base=double.tryParse(thickness.replaceAll(',','.'));
    final valid=base!=null&&base.isFinite&&base>=0&&base<=10000;
    final result=valid?data.estimate(up,base):null;
    final missing=[for(int i=0;i<data.corners;i++)if(data.read(i,up)==null)i+1];
    return SafeArea(child:Padding(padding:EdgeInsets.only(bottom:MediaQuery.viewInsetsOf(context).bottom),
      child:SizedBox(height:MediaQuery.sizeOf(context).height*.83,child:Column(children:[
        Row(children:[
          IconButton(onPressed:widget.close,tooltip:'К обмеру',icon:const Icon(Icons.arrow_back)),
          const Expanded(child:Text('Карта высот',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600))),
          for(final v in [false,true])Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(
            showCheckmark:false,selected:up==v,label:Text(v?'Потолок':'Пол'),
            onSelected:(_)=>setState((){up=v;thickness='0';}))),
        ]),
        Expanded(child:ListView(padding:const EdgeInsets.fromLTRB(14,6,14,24),children:[
          Text('${room?.name??"Комната"} · ${data.face.areaM2.toStringAsFixed(2)} м²'),
          Text('От одной неподвижной линии лазера измеряйте ${up?"вверх до потолка":"вниз до пола"}. Нажмите точку на плане.',style:Theme.of(context).textTheme.bodySmall),
          SizedBox(height:212,child:LayoutBuilder(builder:(_,box){
            final points=data.points.map((p)=>Offset(p.x,p.y)).toList();
            final bounds=(Path()..addPolygon(points.take(data.corners).toList(),true)).getBounds();
            final scale=math.min((box.maxWidth-70)/math.max(1.0,bounds.width),158/math.max(1.0,bounds.height));
            final screen=points.map((p)=>Offset(box.maxWidth/2,106)+(p-bounds.center)*scale).toList();
            return Stack(children:[
              Positioned.fill(child:CustomPaint(painter:_Contour(screen.take(data.corners).toList()))),
              for(int i=0;i<points.length;i++)Positioned(left:screen[i].dx-32,top:screen[i].dy-23,
                child:Builder(builder:(_){
                  final v=data.read(i,up);
                  final delta=v==null?null:v-zero!;
                  final shade=delta==null?const Color(0xff454544):Color.lerp(
                    const Color(0xffacdbc0),const Color(0xffffb788),delta/math.max(1.0,high!-zero!))!;
                  return Semantics(label:data.label(i),button:true,child:GestureDetector(
                    onTap:()=>enter(i),child:Container(width:64,height:46,alignment:Alignment.center,
                      decoration:BoxDecoration(color:shade,borderRadius:BorderRadius.circular(13),
                        border:selected==i?Border.all(color:Colors.white,width:2):null),
                      child:Text('${i==data.corners?"Ц":i+1}\n${delta==null?"—":"+${delta.toStringAsFixed(1)}"}',
                        textAlign:TextAlign.center,style:TextStyle(color:delta==null?Colors.white:Colors.black,fontSize:12)))));
                })),
            ]);
          })),
          Text('На схеме — добавочный слой в мм. Зелёный — минимальный слой.',style:Theme.of(context).textTheme.bodySmall),
          if(values.length>1)Text('Перепад по точкам ${(high!-zero!).toStringAsFixed(1)} мм',style:Theme.of(context).textTheme.titleMedium),
          const SizedBox(height:12),
          TextFormField(key:ValueKey(up),initialValue:thickness,keyboardType:const TextInputType.numberWithOptions(decimal:true),
            decoration:InputDecoration(labelText:'Минимальный слой, мм',errorText:valid?null:'От 0 до 10 000 мм'),
            onChanged:(v)=>setState(()=>thickness=v)),
          if(missing.isNotEmpty)Text('Остались углы ${missing.join(", ")}'),
          if(result!=null)...[
            Text('Средний слой ≈ ${result.mean.toStringAsFixed(1)} мм · ${result.volume.toStringAsFixed(3)} м³'),
            const Text('Оценка по точкам без запаса. Скрытые бугры и ямы между точками могут изменить объём.',style:TextStyle(fontSize:12)),
            if(!up&&room!=null&&result.mean>.005)
              TextButton(onPressed:()=>setScreed(result,room),child:Text(room.materials.roomScreed&&
                (room.materials.screedMm-result.mean).abs()<.005?'Толщина учтена в смете':'Перенести толщину в стяжку')),
          ],
          for(int i=0;i<data.points.length;i++)ListTile(contentPadding:EdgeInsets.zero,title:Text(data.label(i)),
            subtitle:data.height(i)==null?null:Text('Высота ${data.height(i)!.toStringAsFixed(1)} мм'),
            trailing:Text(data.read(i,up)==null?'Ввести':'${data.read(i,up)} мм'),onTap:()=>enter(i)),
        ]))
      ]))));
  }
}

class _Contour extends CustomPainter{
  const _Contour(this.points);
  final List<Offset> points;
  @override void paint(Canvas canvas,Size size){
    final path=Path()..addPolygon(points,true);
    canvas.drawPath(path,Paint()..color=const Color(0x20ffd6b0));
    canvas.drawPath(path,Paint()..style=PaintingStyle.stroke..strokeWidth=2..color=const Color(0xffdcbda0));
  }
  @override bool shouldRepaint(_Contour old)=>true;
}

import '../models/models.dart';
import 'package:flutter/material.dart';
import '../services/electrical_route_bend.dart';
import '../design_system/zamer_tokens.dart';

class BendHandles extends StatelessWidget{
  const BendHandles(this.edit,this.origin,this.scale,{super.key});
  final RouteBend edit;
  final Offset origin;
  final double scale;
  @override
  Widget build(BuildContext context){
    final positions=<int,Offset>{for(final i in edit.legs)i:origin+edit.mid(i)*scale};
    return IgnorePointer(child:Stack(children:[
      for(final i in [...edit.legs.where((i)=>i!=edit.leg),edit.leg])
        Positioned(key:ValueKey('bend-handle-$i'),left:positions[i]!.dx-14,top:positions[i]!.dy-14,
          child:AnimatedContainer(duration:const Duration(milliseconds:140),
            width:28,height:28,alignment:Alignment.center,
            decoration:BoxDecoration(shape:BoxShape.circle,
              color:i==edit.leg?ZamerColors.accent:const Color(0xff302a26),
              border:Border.all(width:1.5,color:const Color(0xfff9d1a7)),
              boxShadow:const [BoxShadow(color:Colors.black45,blurRadius:5)]),
            child:i==edit.leg?Icon(edit.horizontal?Icons.swap_vert:Icons.swap_horiz,
              size:20,color:ZamerColors.accentInk):
              Text('${edit.legs.indexOf(i)+1}',style:const TextStyle(color:Colors.white,fontSize:12)))),
    ]));
  }
}

class BendBar extends StatelessWidget{
  const BendBar(this.edit,{super.key,required this.change,required this.save,required this.busy});
  final RouteBend edit;
  final void Function(VoidCallback) change;
  final VoidCallback save;
  final bool busy;
  @override
  Widget build(BuildContext context){
    final e=edit,legs=e.legs;
    final delta=(e.total-e.original).round();
    final disabled=busy||e.dragging;
    final points={for(final p in e.preview.electricalPoints)p.id:p.label.trim().isEmpty?p.type.label:p.label};
    Widget nudge(int direction)=>IconButton(
      key:ValueKey(direction>0?'bend-plus':'bend-minus'),
      tooltip:direction>0?'Сдвинуть вперёд':'Сдвинуть назад',
      onPressed:disabled?null:()=>change(()=>e.nudge(direction)),
      icon:Icon(e.horizontal?(direction>0?Icons.arrow_downward:Icons.arrow_upward):
        (direction>0?Icons.arrow_forward:Icons.arrow_back)));
    return Material(color:ZamerColors.surface,borderRadius:const BorderRadius.vertical(top:Radius.circular(20)),
      child:Padding(padding:const EdgeInsets.fromLTRB(12,9,12,8),child:Column(mainAxisSize:MainAxisSize.min,
        crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('${points[e.cable.fromPointId]} → ${points[e.cable.toPointId]}',maxLines:1,
          overflow:TextOverflow.ellipsis,style:ZamerTypography.h3),
        Text(e.warning??'Тяни участок поперёк линии. После правки изгибы фиксируются.',maxLines:2,
          overflow:TextOverflow.ellipsis,style:ZamerTypography.caption.copyWith(color:e.warning==null?null:Colors.orange)),
        SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          for(final (n,i) in legs.indexed)Padding(padding:const EdgeInsets.only(right:5),
            child:ChoiceChip(label:Text('${n+1} · ${e.length(i).round()} мм'),
              showCheckmark:false,selected:e.leg==i,visualDensity:VisualDensity.compact,
              onSelected:disabled?null:(_)=>change(()=>e.select(i)))),
        ])),
        Row(children:[
          nudge(-1),
          Expanded(child:DropdownButton<int>(key:const ValueKey('bend-grid'),value:e.grid,isExpanded:true,
            items:[for(final n in [1,10,50,100])DropdownMenuItem(value:n,
              child:FittedBox(child:Text('Шаг $n мм',style:ZamerTypography.bodySmall)))],
            onChanged:disabled?null:(n)=>change(()=>e.grid=n!))),
          nudge(1),
          IconButton(key:const ValueKey('bend-undo'),tooltip:'Отменить сдвиг',
            onPressed:disabled||!e.changed?null:()=>change(e.undo),icon:const Icon(Icons.undo)),
          IconButton(tooltip:'Вернуть сдвиг',onPressed:disabled||!e.canRedo?null:()=>change(e.redo),icon:const Icon(Icons.redo)),
        ]),
        Row(children:[
          Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text('${e.total.round()} мм   (Δ ${delta>0?"+":""}$delta)',style:ZamerTypography.bodySmall),
            Text('Без запаса · Z ${e.route.vertices[e.leg].zMm.round()} мм',style:ZamerTypography.caption),
          ])),
          FilledButton(key:const ValueKey('bend-save'),onPressed:disabled||!e.changed?null:save,
            child:const Text('Сохранить')),
        ]),
      ])));
  }
}

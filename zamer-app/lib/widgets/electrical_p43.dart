import 'package:flutter/material.dart';
import '../services/electrical_schemes.dart';
import '../services/electrical_p36.dart';
import '../models/electrical_design_draft.dart';
import '../models/models.dart';

class MotionPress extends StatefulWidget {
  const MotionPress({super.key,required this.child});
  final Widget child;
  @override
  State<MotionPress> createState()=>_MotionPressState();
}
class _MotionPressState extends State<MotionPress>{
  bool down=false;
  void release(PointerEvent e){if(down)setState(()=>down=false);}
  @override
  Widget build(BuildContext context)=>Listener(onPointerDown:(_)=>setState(()=>down=true),
    onPointerUp:release,onPointerCancel:release,child:AnimatedScale(
      duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:Duration(milliseconds:down?70:180),
      curve:Curves.easeOutCubic,scale:down ? .94 : 1,child:widget.child));
}

class PageArrival extends StatelessWidget{
  const PageArrival({super.key,required this.child,this.reverse=false});
  final Widget child;
  final bool reverse;
  @override
  Widget build(BuildContext context)=>TweenAnimationBuilder<double>(
    duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:270),
    curve:Curves.easeOutCubic,tween:Tween(begin:0.0,end:1.0),child:child,
    builder:(_,v,w)=>Opacity(opacity:.25+.75*v,child:Transform.translate(
      offset:Offset((reverse?-26:26)*(1-v),0),child:w)));
}

class BoardGuide extends StatelessWidget{
  const BoardGuide(this.plan,{super.key,required this.path,required this.supply,required this.loads,required this.checks});
  final PanelPlan plan;
  final ValueChanged<int> path;
  final VoidCallback supply,loads,checks;
  @override
  Widget build(BuildContext context){
    final lines=plan.lines;
    final missing=lines.where((l)=>l.demandWatts==null||l.pointIds.any((id)=>plan.result.consumers[id]?.estimated==true)).length;
    final absent=lines.indexed.where((e)=>plan.device(e.$1)?.breakerAmps==null).length;
    final input=plan.supply.inputBreakerAmps;
    const accent=Color(0xffffd09b);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      Material(color:const Color(0xff302b26),borderRadius:BorderRadius.circular(18),
        child:Column(children:[
          ListTile(key:const ValueKey('board-input-guide'),leading:const Icon(Icons.power_outlined,color:accent),
            title:Text(input==null?'Укажи ввод по документам':'Ввод · ${rating(input," А")}'),
            subtitle:Text('${plan.supply.phasesCount} фаз. · питание всего щита'),onTap:supply,
            trailing:const Icon(Icons.chevron_right)),
          const Divider(height:1),
          ListTile(leading:const Icon(Icons.bolt_outlined,color:accent),
            title:Text(missing>0?'Уточни нагрузки · $missing':'Группы · ${lines.length}'),
            subtitle:Text('Без номинала · $absent'),onTap:missing>0?loads:checks,
            trailing:const Icon(Icons.chevron_right)),
        ])),
      if(lines.isNotEmpty)...[
        const SizedBox(height:10),
        const Text('Что питает каждый автомат',style:TextStyle(fontWeight:FontWeight.bold)),
        const Text('Выбери группу, чтобы увидеть путь до приборов.',style:TextStyle(color:Colors.white70,fontSize:12)),
        const SizedBox(height:6),
        SizedBox(height:84,child:ListView.separated(scrollDirection:Axis.horizontal,itemCount:lines.length,
          separatorBuilder:(_,i)=>const SizedBox(width:8),itemBuilder:(_,i){
            final l=lines[i],m=plan.device(i);
            final lamp=l.kind==ElectricalConsumerKind.lighting;
            final type=m?.protection==ElectricalProtection.rcbo?'Дифавтомат':'Автомат';
            return MotionPress(child:Material(color:const Color(0xff272624),borderRadius:BorderRadius.circular(15),
              child:InkWell(key:ValueKey('guide-line-$i'),onTap:()=>path(i),borderRadius:BorderRadius.circular(15),
                child:SizedBox(width:182,child:Padding(padding:const EdgeInsets.symmetric(horizontal:10,vertical:6),
                  child:Column(crossAxisAlignment:CrossAxisAlignment.start,mainAxisAlignment:MainAxisAlignment.spaceEvenly,children:[
                    Row(children:[Icon(lamp?Icons.lightbulb_outline:Icons.power_outlined,size:16,color:accent),
                      const SizedBox(width:5),Text('C${i+1}',style:const TextStyle(color:accent)),
                      const Spacer(),const Icon(Icons.arrow_forward,size:16)]),
                    Text(plan.title(i),maxLines:1,overflow:TextOverflow.ellipsis,style:const TextStyle(fontWeight:FontWeight.bold,fontSize:13)),
                    Text('$type · ${plan.label(i)}',style:const TextStyle(fontSize:11,color:Colors.white70),maxLines:1,overflow:TextOverflow.ellipsis),
                  ]))))));
          })),
      ],
    ]);
  }
}

class MasterGuide extends StatelessWidget{
  const MasterGuide(this.plan,{super.key,required this.edit});
  final PanelPlan plan;
  final ValueChanged<ElectricalPoint> edit;
  @override
  Widget build(BuildContext context){
    final floor=plan.floor;
    final masters=floor.electricalPoints.where((p)=>floor.electricalDesignDraft?.masters.containsKey(p.id)==true).toList();
    if(masters.isEmpty)return const SizedBox.shrink();
    return Column(children:[for(final p in masters)Builder(builder:(_){
      final ids=MasterLight.targets(floor,p.id);
      final groups=floor.lightGroups.where((g)=>ids.contains(g.id));
      final lamps=groups.expand((g)=>g.lightIds).toSet();
      final affected=plan.lines.indexed.where((e)=>e.$2.pointIds.any(lamps.contains));
      return Material(color:Colors.transparent,child:ExpansionTile(key:ValueKey('master-guide-${p.id}'),
        tilePadding:EdgeInsets.zero,leading:const Icon(Icons.power_settings_new),
        title:Text('Мастер · ${p.label.isEmpty?"Свет":p.label}'),
        subtitle:Text('Светильников · ${lamps.length}   /   Нужен выбор управления'),
        expandedCrossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('Клавиша → модуль управления → свет',style:TextStyle(color:Color(0xffffd09b),fontWeight:FontWeight.bold)),
          const Text('Контактор или реле подбирают по схеме и нагрузке. Защита линий задаётся отдельно. Модуль пока не включён в рейку и смету.',style:TextStyle(fontSize:12)),
          if(lamps.isEmpty)const Text('Подключи светильники к группам света.'),
          for(final (i,l) in affected)ListTile(dense:true,contentPadding:EdgeInsets.zero,
            title:Text('C${i+1} · ${plan.title(i)}'),
            subtitle:Text(l.pointIds.where(lamps.contains).map(plan.names.point).join(', ')),
            trailing:Text('${l.pointIds.where(lamps.contains).length} из ${l.pointIds.length}')),
          if(affected.any((e)=>!e.$2.pointIds.every(lamps.contains)))
            const Text('Выбрана часть линии. Отключение всей линии затронет и другие точки.',style:TextStyle(color:Colors.orangeAccent)),
          TextButton(onPressed:()=>edit(p),child:const Text('Изменить группы света')),
        ]));
    })]);
  }
}

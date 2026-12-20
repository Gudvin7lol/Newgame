import 'package:flutter/material.dart';
import 'electrical_photos.dart';
import 'package:printing/printing.dart';
import '../services/electrical_job.dart';
import '../services/electrical_report.dart';
import 'electrical_interactive.dart';

class JobTray extends StatefulWidget {
  const JobTray(this.data,{super.key,required this.refresh,required this.save,required this.elevation});
  final ElectricalJob data;
  final VoidCallback refresh,save,elevation;
  @override
  State<JobTray> createState()=>_JobTrayState();
}
class _JobTrayState extends State<JobTray>{
  ElectricalJob get job=>widget.data;
  bool exporting=false;
  static const accent=Color(0xffffd09b);
  static const small=TextStyle(fontSize:12,color:Colors.white70);
  Future<void> price(String key)async{
    final old=job.design.electricalPrices[key];
    var value=old?.toString()??'';
    final answer=await showDialog<double>(context:context,builder:(ctx)=>StatefulBuilder(builder:(ctx,local){
      final v=double.tryParse(value.trim().replaceAll(',','.'));
      final valid=v!=null&&v.isFinite&&v>=0&&v<=1000000000;
      return AlertDialog(title:Text(job.items[key]!.name),content:TextFormField(initialValue:value,
        autofocus:true,keyboardType:const TextInputType.numberWithOptions(decimal:true),
        onChanged:(s)=>local(()=>value=s),
        decoration:InputDecoration(labelText:'₽ за ${job.items[key]!.unit}',helperText:'0 — без цены')),
        actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
          FilledButton(onPressed:valid?()=>Navigator.pop(ctx,v):null,child:const Text('Применить'))]);
    }));
    if(answer==null||!mounted)return;
    job.design.electricalPrices[key]=answer;job.dirty=true;widget.refresh();
  }
  Future<void> pdf()async{
    setState(()=>exporting=true);
    try{
      final copy=ElectricalJob(job.floor);
      final bytes=await electricalReport(copy);
      if(mounted)await Printing.sharePdf(bytes:bytes,filename:'Zamer-Electric.pdf');
    }catch(e){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Не удалось подготовить или отправить PDF')));
    }finally{if(mounted)setState(()=>exporting=false);}
  }
  @override
  Widget build(BuildContext context){
    final s=job.current;
    final checked=s!=null&&s.valid&&job.design.installed.contains(s.token);
    final tab=job.tab;
    return Material(color:const Color(0xff24211f),child:Padding(padding:const EdgeInsets.fromLTRB(12,4,12,8),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          for(final (i,t) in ['Монтаж','Смета','Проверка · ${job.notes.length}'].indexed)
            Padding(padding:const EdgeInsets.only(right:5),child:ChoiceChip(key:ValueKey('job-tab-$i'),showCheckmark:false,
              label:Text(t),selected:i==tab,onSelected:(_){job.tab=i;widget.refresh();})),
        ])),
        SizedBox(height:(MediaQuery.sizeOf(context).height*(tab==0 ? 0.22 : 0.32)).clamp(110,320).toDouble(),
          child:SoftEntry(key:ValueKey(tab==0?'step-${job.at}':'tab-$tab'),child:ListView(
            padding:EdgeInsets.zero,children:[
              if(tab==0)...[
                if(s==null)const Text('Сначала создай физические трассы или соединения коробки.'),
                if(s!=null)...[
                  Row(children:[
                    IconButton(key:const ValueKey('job-prev'),onPressed:job.at==0?null:(){job.at--;widget.refresh();},icon:const Icon(Icons.chevron_left)),
                    Expanded(child:Text('${job.at+1} / ${job.steps.length}    Готово · ${job.completed}',textAlign:TextAlign.center,style:small)),
                    IconButton(key:const ValueKey('step-photo'),tooltip:'Фото прокладки',
                      onPressed:()=>showSitePhotos(context,job,target:s.cable==null?'b:${s.box}':'c:${s.cable}'),
                      icon:const Icon(Icons.add_a_photo_outlined)),
                    IconButton(key:const ValueKey('job-next'),onPressed:job.at+1==job.steps.length?null:(){job.at++;widget.refresh();},icon:const Icon(Icons.chevron_right)),
                  ]),
                  Text(s.title,style:const TextStyle(color:accent,fontWeight:FontWeight.bold)),
                  Text(s.body,style:small),
                  if(!s.valid)const Text('Сверь схему и геометрию перед отметкой.',style:TextStyle(color:Colors.orangeAccent)),
                ],
                TextButton.icon(onPressed:widget.elevation,icon:const Icon(Icons.architecture),label:Text(job.dirty?'Сохранить и открыть развёртки':'Развёртки стен')),
                const Text('Нажми точку на плане для выбора связанного шага. Сверяй с рабочим проектом.',style:small),
              ]else if(tab==1)...[
                Text('Материалы ${job.sum(false).toStringAsFixed(2)} ₽   ·   Работы ${job.sum(true).toStringAsFixed(2)} ₽'),
                Text('Без цены · ${job.unpriced}. Нажми строку для ввода цены.',style:small),
                SwitchListTile(contentPadding:EdgeInsets.zero,title:const Text('Включить в бюджет проекта'),
                  subtitle:const Text('Плановые расходы. В Lab хранятся на этом плане.',style:small),
                  value:job.design.includeEstimate,onChanged:(v){job.design.includeEstimate=v;job.dirty=true;widget.refresh();}),
                Text('Запас кабеля · ${job.design.reservePercent.round()}%',style:small),
                Slider(min:0,max:100,divisions:100,value:job.design.reservePercent,onChanged:(v){
                  job.design.reservePercent=v;job.dirty=true;job.rebuild();widget.refresh();
                }),
                const Text('Индивидуальный запас важнее процента. Рамки и подрозетники посчитаны для встраиваемых механизмов.',style:small),
                for(final work in [false,true])...[
                  Text(work?'Работы':'Материалы',style:const TextStyle(color:accent)),
                  for(final e in job.items.entries.where((e)=>e.value.work==work))
                    ListTile(contentPadding:EdgeInsets.zero,title:Text(e.value.name),
                      subtitle:Text('${e.value.qty.toStringAsFixed(2)} ${e.value.unit} × ${job.design.electricalPrices[e.key]??"—"} ₽'),
                      onTap:()=>price(e.key),trailing:const Icon(Icons.edit_outlined,size:17)),
                ]
              ]else ...[
                const Text('Проверка комплектности. Защиту и условия монтажа проверяет специалист.'),
                if(job.notes.isEmpty)const Text('Нет замечаний по ведомости.'),
                for(final note in job.notes)Padding(padding:const EdgeInsets.symmetric(vertical:5),child:Text(note,style:small)),
              ]
            ]))),
        Row(children:[
          if(s!=null)Expanded(child:TextButton.icon(key:const ValueKey('job-mark'),
            onPressed:s.valid?(){job.mark(!checked);widget.refresh();}:null,
            icon:Icon(checked?Icons.check_circle:Icons.radio_button_unchecked),
            label:Text(checked?'Готово':'Отметить'))),
          if(s==null)const Spacer(),
          TextButton(key:const ValueKey('job-pdf'),onPressed:exporting?null:pdf,child:Text(exporting?'…':'PDF')),
          Flexible(child:FilledButton(key:const ValueKey('job-save'),onPressed:job.dirty?widget.save:null,
            child:const FittedBox(child:Text('Сохранить')))),
        ]),
      ])));
  }
}

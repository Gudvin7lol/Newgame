import 'package:flutter/material.dart';
import '../models/models.dart';
import '../models/electrical_design_draft.dart';
import '../services/electrical_din_layout.dart';
import '../services/electrical_panel_catalog.dart';
import 'electrical_interactive.dart';

class AutoPanel extends StatefulWidget {
  const AutoPanel({super.key,required this.floor,required this.save});
  final FloorPlan floor;
  final Future<void> Function(FloorPlan) save;
  @override
  State<AutoPanel> createState()=>_AutoPanelState();
}
class _AutoPanelState extends State<AutoPanel>{
  final values=<int,String>{};
  bool open=false;
  late final initial=PanelEditor(ElectricalDinLayout(widget.floor));
  double? read(int id){
    final raw=values[id]?.trim()??'';
    if(raw.isEmpty)return null;
    final n=double.tryParse(raw.replaceAll(',','.'));
    if(n==null||!n.isFinite||n<=0)throw const FormatException('Введите положительное число.');
    return n;
  }
  PanelEditor compute(){
    final d=ElectricalDinLayout(widget.floor);
    final input=read(-1);
    if(input!=null && d.design.settings.inputBreakerAmps==null){
      d.design.settings=ElectricalSupplyDraft.fromJson({...d.design.settings.toJson(),'inputBreakerAmps':input});
    }
    d.cabinet.faultKa??=read(-2);
    final e=PanelEditor(d);
    for(final i in values.keys.where((v)=>v>=0)){
      final iz=read(i);
      if(iz!=null && e.plan.device(i)?.adjustedAmpacityAmps==null && !e.d.stale(i))
        e.setData(i,iz:iz,fault:e.cab.faultKa);
    }
    return e;
  }
  Widget field(int id,String label,String unit)=>Padding(padding:const EdgeInsets.only(top:8),
    child:TextFormField(key:ValueKey('auto-field-$id'),initialValue:values[id],
      keyboardType:const TextInputType.numberWithOptions(decimal:true),
      onChanged:(v)=>setState(()=>values[id]=v),
      decoration:InputDecoration(labelText:label,suffixText:unit,isDense:true,border:const OutlineInputBorder())));
  @override
  Widget build(BuildContext context){
    final plan=initial.plan;
    if(plan.lines.isEmpty)return const SizedBox.shrink();
    PanelEditor? result;
    var report=<String>[];
    String? error;
    if(open){
      try{
        final editor=compute();
        report=editor.fillMissing();
        result=editor;
      }on FormatException catch(e){error=e.message;}
    }
    final ready=result!=null && plan.lines.indexed.any((pair)=>plan.device(pair.$1)?.breakerAmps==null && result!.plan.device(pair.$1)?.breakerAmps!=null);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      FilledButton.icon(key:const ValueKey('auto-board'),icon:Icon(open?Icons.expand_less:Icons.auto_awesome),
        onPressed:()=>setState(()=>open=!open),label:Text(open?'Свернуть':'Автоподбор автоматов')),
      AnimatedSize(duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:230),
        alignment:Alignment.topCenter,child:!open?const SizedBox.shrink():SoftEntry(child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            const Text('Предварительный подбор · 1 фаза. Ручные номиналы сохраняются. Оценочные мощности уточни в нагрузках.'),
            if(plan.supply.inputBreakerAmps==null)field(-1,'Ввод по документам','А'),
            if(initial.cab.faultKa==null)field(-2,'Максимальный ток КЗ','кА'),
            if(error!=null)Text(error,style:const TextStyle(color:Colors.orangeAccent)),
            if(report.isNotEmpty)Padding(padding:const EdgeInsets.symmetric(vertical:10),
              child:Text(report.first,style:Theme.of(context).textTheme.titleMedium)),
            for(final (i,l) in plan.lines.indexed)...[
              const Divider(),
              Text('C${i+1} · ${plan.title(i)}',style:const TextStyle(fontWeight:FontWeight.w700)),
              Text('Ток нагрузки · ${plan.amps(i)?.toStringAsFixed(2)??"—"} А'),
              if(plan.device(i)?.breakerAmps==null && plan.device(i)?.adjustedAmpacityAmps==null &&
                !plan.stale(i)&&!initial.d.stale(i))
                field(i,'Допустимый ток с поправками','А'),
              if(report.isNotEmpty)Text(report[i+1].split(' · ').skip(1).join(' · '),
                style:TextStyle(color:result?.plan.device(i)?.breakerAmps==null?Colors.orangeAccent:Colors.tealAccent)),
            ],
            const Text('Эскиз для проверки проектировщиком. Подбор не проверяет все условия защиты.'),
            FilledButton(key:const ValueKey('apply-auto-board'),onPressed:!ready?null:()async{
              try{
                final next=FloorPlan.fromJson(widget.floor.toJson())..electricalDesignDraft=result!.d.apply();
                await widget.save(next);
              }on FormatException catch(e){if(context.mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.message)));}
            },child:const Text('Применить подбор')),
          ])))]); 
  }
}

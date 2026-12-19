import 'package:flutter/material.dart';
import '../design_system/zamer_tokens.dart';
import '../models/electrical_design_draft.dart';
import '../services/electrical_din_layout.dart';
import '../services/electrical_panel_catalog.dart';
import '../services/electrical_schemes.dart';
import 'electrical_din_view.dart';

class PanelLinks extends StatelessWidget {
  const PanelLinks(this.d,{super.key});
  final ElectricalDinLayout d;

  @override
  Widget build(BuildContext context) {
    final nets=<String,List<String>>{};
    final parts=<String,int>{};
    final spans=<String>[];
    final knownRcds={
      for(final k in d.headPlaces.keys)
        if(railProduct(d,-3-k)?.role==PanelRole.rcd) d.heads[k].name,
    };
    var jumpers=0;
    for(var r=0;r<d.rows;r++){
      final row=d.slots[r];
      var prev='',start=0;
      void finish(int end){
        if(prev.isEmpty) return;
        if(end-start==1) {
          jumpers++;
        } else {
          spans.add('Рейка ${r+1} · места ${start+1}–$end · ${prev.split("|").first}');
        }
      }
      for(var c=0;c<row.length;c++){
        final i=row[c];
        var key='';
        if(i!=null && i!=-1){
          final p=railProduct(d,i);
          final first=i<0?d.headPlaces[-3-i]!.slot==c:d.places[i]!.slot==c;
          if(first && p!=null) parts.update(p.sku,(n)=>n+1,ifAbsent:()=>1);
          if(i>=0 && first){
            final m=d.device(i);
            final shared=m?.protection==ElectricalProtection.groupRcd ? m?.rcdId : null;
            final individual=m?.protection==ElectricalProtection.rcbo;
            final name=individual?'Дифавтомат C${i+1}':shared==null?'Уточнить N':'N · $shared';
            nets.putIfAbsent(name,()=>[]).add('C${i+1}');
            if(p?.role==PanelRole.breaker && shared!=null && shared.isNotEmpty &&
                d.phase(i)=='L1' && knownRcds.contains(shared)) {
              key='$shared|${p!.series}|${p.brand}';
            } else if(p!=null) {
              jumpers++;
            }
          }
        }
        if(prev!=key) { finish(c); start=c; prev=key; }
      }
      finish(row.length);
    }
    Widget bus(String id,String labels, Color color)=>Padding(padding:const EdgeInsets.only(top:9),
      child:DecoratedBox(decoration:BoxDecoration(border:Border(left:BorderSide(color:color,width:4))),
        child:Padding(padding:const EdgeInsets.only(left:10),child:Column(
          crossAxisAlignment:CrossAxisAlignment.start,children:[
            Text(id,style:TextStyle(color:color,fontWeight:FontWeight.w700)),Text(labels),
          ]))));
    return Card(key:const ValueKey('panel-links'),child:Padding(padding:const EdgeInsets.all(14),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        const Text('Шины и перемычки',style:ZamerTypography.h3),
        const Text('Эскиз при раздельных N и PE. Показаны размещённые линии.',style:ZamerTypography.caption),
        if(d.places.isNotEmpty) bus('PE · общая',d.places.keys.map((i)=>'C${i+1}').join('   '),const Color(0xff9ed5a5)),
        for(final e in nets.entries) bus(e.key,e.value.join('   '),const Color(0xff91c8ff)),
        const SizedBox(height:12),
        Text('Возможные гребёнки · ${spans.length}'),
        for(final span in spans) Text(span,style:ZamerTypography.caption),
        Text('Отдельное питание · $jumpers апп.'),
        const Text('Оценка для выбранных моделей. Проверь шины, перемычки и совместимость клемм по документации.',style:ZamerTypography.caption),
        if(parts.isNotEmpty) ExpansionTile(tilePadding:EdgeInsets.zero,title:const Text('Список аппаратов'),
          children:[for(final e in parts.entries) ListTile(contentPadding:EdgeInsets.zero,
            title:Text('${e.value} × ${productOf(e.key)!.description}'),subtitle:Text(e.key))]),
      ])));
  }
}

class PanelCatalogView extends StatefulWidget {
  const PanelCatalogView(this.layout,{super.key,this.initial=-1,this.rcd=false});
  final ElectricalDinLayout layout;
  final int initial;
  final bool rcd;
  @override
  State<PanelCatalogView> createState()=>_CatalogState();
}

class _CatalogState extends State<PanelCatalogView>{
  late final editor=PanelEditor(widget.layout);
  ElectricalDinLayout get d=>widget.layout;
  late int i=widget.initial;
  late PanelRole role=i<0?PanelRole.input:widget.rcd?PanelRole.rcd:PanelRole.breaker;
  String? brand,group,message;
  final scroll=ScrollController();
  final fault=TextEditingController(),iz=TextEditingController();

  @override
  void initState(){
    super.initState();
    fields();
  }
  void fields(){
    group=i<0?null:editor.plan.shared(i);
    fault.text=d.cabinet.faultKa==null?'':rating(d.cabinet.faultKa);
    final max=i<0?null:editor.plan.device(i)?.adjustedAmpacityAmps;
    iz.text=max==null?'':rating(max);
  }
  @override
  void dispose(){
    scroll.dispose();fault.dispose();iz.dispose();
    super.dispose();
  }
  double? read(TextEditingController c){
    final raw=c.text.trim();
    if(raw.isEmpty) return null;
    final n=double.tryParse(raw.replaceAll(',','.'));
    if(n==null || !n.isFinite || n<=0) throw const FormatException('Введи положительное число.');
    return n;
  }
  bool update(void Function() fn){
    FocusScope.of(context).unfocus();
    var ok=true;
    setState((){
      message=null;
      try{
        if(read(fault)!=d.cabinet.faultKa || (i>=0 && read(iz)!=editor.plan.device(i)?.adjustedAmpacityAmps)){
          editor.setData(i,iz:read(iz),fault:read(fault));
          report=[];
        }
        fn();
        fields();
      } on FormatException catch(e){ message=e.message;ok=false; }
    });
    return ok;
  }
  void select(int line,{bool rcd=false}){
    if(update((){
      i=line;
      role=i<0?PanelRole.input:rcd?PanelRole.rcd:
        editor.plan.device(i)?.protection==ElectricalProtection.rcbo?PanelRole.rcbo:PanelRole.breaker;
    })) { scroll.jumpTo(0); }
  }
  List<String> report=[];
  bool preferDiff=false;

  @override
  Widget build(BuildContext context){
    final plan=editor.plan,cab=d.cabinet;
    final target=group??editor.nextId();
    final selected=switch(role){
      PanelRole.input=>cab.inputSku,PanelRole.rcd=>cab.rcdSkus[target],_=>d.getItem(i)?.model,
    };
    final options=panelCatalog.where((p)=>p.role==role && (brand==null||p.brand==brand)).toList();
    final matches=editor.candidates(i,role,brand);
    final recommended=matches.firstOrNull;
    final pending=i>=0 && role!=PanelRole.rcd &&
      (plan.amps(i)==null || plan.amps(i)!<=0 || editor.estimated(i) || plan.device(i)?.adjustedAmpacityAmps==null);
    final missing=options.isEmpty?'У этой марки нет моделей в этом разделе':
      editor.block(i,options.last,strict:true)??'Проверь данные линии';
    final notes=panelNotes(d);
    final current=i>=0?plan.device(i):null;
    Widget number(String label,TextEditingController c)=>TextField(controller:c,
      keyboardType:const TextInputType.numberWithOptions(decimal:true),decoration:InputDecoration(labelText:label),
      onSubmitted:(_)=>update((){}));
    return Scaffold(
      appBar:AppBar(title:const Text('Подбор аппаратов',style:TextStyle(fontSize:18))),
      body:SafeArea(child:Column(children:[
        Expanded(child:SingleChildScrollView(controller:scroll,padding:const EdgeInsets.fromLTRB(14,4,14,20),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            DropdownButton<int>(value:i,isExpanded:true,items:[
              DropdownMenuItem(value:-1,child:Text('Ввод · ${rating(plan.supply.inputBreakerAmps," А")}')),
              for(var j=0;j<plan.lines.length;j++) DropdownMenuItem(value:j,
                child:Text('C${j+1} · ${plan.title(j)}',overflow:TextOverflow.ellipsis)),
            ],onChanged:(v){if(v!=null)select(v);}),
            if(i<0) const Text('Выбери ввод по документам. Заданный номинал меняется в параметрах питания.',style:ZamerTypography.caption)
            else ...[
              Text('Нагрузка ${rating(plan.amps(i)," А")}${editor.estimated(i)?" · оценка":""}   /   ${plan.label(i)}   ${plan.shared(i)??""}'),
              Wrap(spacing:6,children:[
                for(final (mode,title) in const [(PanelRole.breaker,'Автомат'),(PanelRole.rcbo,'Дифавтомат'),(PanelRole.rcd,'УЗО')])
                  ChoiceChip(label:Text(title),selected:mode==role,showCheckmark:false,
                    onSelected:(_)=>update(()=>role=mode)),
              ]),
              if(role==PanelRole.rcd)...[
                Wrap(spacing:6,children:[
                  for(final name in [...d.heads.where((h)=>h.line!=null).map((h)=>h.name),editor.nextId()])
                    ChoiceChip(label:Text(name==editor.nextId()?'+ $name':name),
                      selected:name==target,onSelected:(_)=>setState(()=>group=name)),
                ]),
                Text('При выборе модели $target изменятся линии ${{...?plan.branches["rcd:$target"],i}.map((j)=>"C${j+1}").join(", ")}. Автомат выбирается отдельно.',style:ZamerTypography.caption),
              ] else if(role==PanelRole.rcbo && plan.shared(i)!=null)
                const Text('Линия выйдет из группы УЗО.',style:ZamerTypography.caption)
              else if(role==PanelRole.breaker && current?.protection==ElectricalProtection.rcbo)
                const Text('Дифавтомат будет заменён. Дифференциальную защиту задай отдельно.',style:ZamerTypography.caption),
            ],
            Row(children:[
              Expanded(child:number('Макс. КЗ, кА',fault)),
              if(i>=0)...[const SizedBox(width:8),Expanded(child:number('Ток кабеля Iz, А',iz))],
              IconButton(tooltip:'Пересчитать',icon:const Icon(Icons.refresh),onPressed:()=>update((){})),
            ]),
            const Text('Iz — допустимый ток кабеля с поправками. КЗ — на щите. После ввода нажми ↻.',style:ZamerTypography.caption),
            Wrap(spacing:6,children:[for(final name in [null,'IEK','Schneider'])
              ChoiceChip(label:Text(name??'Все'),selected:brand==name,showCheckmark:false,
                onSelected:(_)=>update((){brand=name;report=[];}))]),
            Container(decoration:BoxDecoration(
              color:ZamerColors.surfaceLow,borderRadius:BorderRadius.circular(16)),
              padding:const EdgeInsets.all(10),margin:const EdgeInsets.symmetric(vertical:8),
              child:Material(type:MaterialType.transparency,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                const Text('Весь щит',style:ZamerTypography.h3),
                SwitchListTile.adaptive(contentPadding:EdgeInsets.zero,dense:true,
                  title:const Text('Дифавтоматы для свободных линий'),value:preferDiff,
                  onChanged:(v)=>setState((){preferDiff=v;report=[];})),
                const Text('По подтверждённым нагрузкам, вводу, КЗ и Iz. Во влажных зонах без общего УЗО ищем дифавтомат. Ручные номиналы сохранятся.',style:ZamerTypography.caption),
                FilledButton.tonalIcon(key:const ValueKey('panel-auto-fill'),icon:const Icon(Icons.auto_awesome,size:17),
                  onPressed:()=>update((){
                    report=editor.fillMissing(brand:brand,differential:preferDiff);
                    message=report.first;
                  }),label:const Text('Подобрать автоматы')),
                if(report.isNotEmpty) ExpansionTile(key:ValueKey(report),initiallyExpanded:true,
                  tilePadding:EdgeInsets.zero,title:Text(report.first),children:[
                    for(final (index,row) in report.skip(1).indexed)
                      ListTile(contentPadding:EdgeInsets.zero,dense:true,title:Text(row),
                        trailing:const Icon(Icons.chevron_right),onTap:()=>select(index)),
                  ]),
              ]))),
            if(pending) const Text('Для подбора нужны подтверждённая нагрузка и ток Iz.',style:ZamerTypography.caption),
            Text(recommended==null?'Подбор · $missing':role==PanelRole.input?
              'Совпадение по вводу и кА':'Первый вариант по фильтру · ${recommended.sku}',
              style:const TextStyle(color:ZamerColors.accent,fontWeight:FontWeight.w600)),
            Text(role==PanelRole.rcd?'Фильтр УЗО по номиналу ввода. Согласование с автоматом требует проверки.':
              'Без полных данных доступен ручной эскиз. Выбор заменит текущую маркировку.',style:ZamerTypography.caption),
            for(final p in options) Builder(builder:(_){
              final reason=editor.block(i,p);
              final active=selected==p.sku && (role==PanelRole.input?plan.supply.inputBreakerAmps==p.amps:
                role==PanelRole.rcd?plan.shared(i)==target && agrees(p,current):
                railProduct(d,i)==p);
              return Card(color:active?ZamerColors.surfaceLow:null,child:ListTile(
                key:ValueKey('sku-${p.sku}'),contentPadding:const EdgeInsets.symmetric(horizontal:10),
                enabled:reason==null,
                leading:Icon(active?Icons.check_circle:p==recommended?Icons.star_outline:Icons.add_circle_outline,
                  color:active||p==recommended?ZamerColors.accent:null),
                title:Text('${p.brand} · ${p.description}',style:const TextStyle(fontSize:14)),
                subtitle:Text(reason??'${p.sku} · ${p.width} мод.'),
                onTap:reason==null?()=>update((){
                  editor.choose(i,p,group:target);
                  report=[];
                  message='Выбран ${p.sku}';
                }):null,
              ));
            }),
            const SizedBox(height:12),
            const Text('Резерв щита',style:ZamerTypography.h3),
            Wrap(spacing:6,children:[for(final n in [0,10,20,30]) ChoiceChip(label:Text('$n%'),
              selected:cab.reservePercent==n,showCheckmark:false,onSelected:(_)=>update((){
                cab.reservePercent=n;d.pack();
              }))]),
            const Text('Включает места в начале рейки. В авторежиме добавляются целые рейки.',style:ZamerTypography.caption),
            if(cab.rows!=0||!d.complete) TextButton(onPressed:()=>update((){
              d.resize(rows:0,columns:cab.columns,reserved:cab.reserved);
            }),child:const Text('Автоматически выбрать число реек')),
            ElectricalDinRails(layout:d,open:(j)=>select(j),openHead:(j)=>select(j,rcd:true)),
            for(final note in [...notes,...d.issues.values]) Text('• $note'),
            PanelLinks(d),
            const Text('Это предварительный эскиз. Не проверены заземление, время отключения, утечки, селективность и координация защиты. Нужна проверка проектировщика.',style:ZamerTypography.caption),
          ]))),
        Padding(padding:const EdgeInsets.fromLTRB(12,6,12,8),child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            if(message!=null) Text(message!,maxLines:2,overflow:TextOverflow.ellipsis),
            Text('Занято ${d.used}/${d.capacity} · запас ${d.spare} мод. · реек ${d.rows}',style:ZamerTypography.caption),
            FilledButton(key:const ValueKey('panel-save'),onPressed:d.complete?(){
              ElectricalDesignDraft? result;
              if(update(()=>result=d.apply())) Navigator.pop(context,result);
            }:null,child:Text(d.complete?'Сохранить эскиз':'Проверь компоновку')),
          ])),
      ])));
  }
}

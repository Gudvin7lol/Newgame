import 'electrical_assembly.dart';
import 'package:flutter/material.dart';
import 'electrical_pictorial.dart';
import 'electrical_path.dart';
import 'electrical_interactive.dart';
import '../services/electrical_generation.dart';
import '../models/models.dart';
import '../models/electrical_design_draft.dart';
import '../models/electrical_network.dart';
import '../services/electrical_auto_groups.dart';
import '../services/electrical_schemes.dart';
import '../services/electrical_junction_edit_service.dart';
import '../services/electrical_din_layout.dart';
import '../services/electrical_panel_catalog.dart';
import '../services/electrical_route_service.dart';

const _gold=Color(0xFFFFCF9C), _teal=Color(0xFF92D6C6), _red=Color(0xFFFF9985);
const _small=TextStyle(fontSize:12,color:Color(0xFFCDC6BB),height:1.35);
const _strong=TextStyle(fontWeight:FontWeight.w700,fontSize:14);
BoxDecoration _panel(Color accent)=>BoxDecoration(
  color:Color.alphaBlend(accent.withValues(alpha:.05),const Color(0xFF201F1F)),
  borderRadius:BorderRadius.circular(13),border:Border.all(color:accent.withValues(alpha:.32)));

class _Fork extends CustomPainter {
  const _Fork(this.last,this.color);
  final bool last;
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final y=size.height/2;
    final pen=Paint()..color=color..strokeWidth=1.6;
    canvas.drawLine(const Offset(9,0),Offset(9,last?y:size.height),pen);
    canvas.drawLine(Offset(9,y),Offset(26,y),pen);
    canvas.drawCircle(Offset(9,y),3,pen);
  }
  @override
  bool shouldRepaint(_Fork old)=>last!=old.last || color!=old.color;
}

Widget _branch(Widget child,{required bool last,Color color=_gold})=>
  CustomPaint(painter:_Fork(last,color),child:Padding(
    padding:const EdgeInsets.fromLTRB(26,4,0,4),child:child));

Widget _node({required String code,required String title,required String sub,required Color color,
    required VoidCallback tap,String? tag,String? warn}) =>
  Material(color:Colors.transparent,child:InkWell(key:tag==null?null:ValueKey(tag),
    onTap:tap,borderRadius:BorderRadius.circular(13),child:Ink(decoration:_panel(color),
      padding:const EdgeInsets.fromLTRB(10,10,6,10),child:Row(children:[
        SizedBox(height:52,child:ModuleFace(differential:color==_teal,
          missing:code.contains('Не задан')||title.endsWith('· —'))),
        const SizedBox(width:8),
        Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
          Text(code,style:_small.copyWith(color:color,fontWeight:FontWeight.w700,letterSpacing:.45)),
          const SizedBox(height:3),Text(title,style:_strong),
          if(sub.isNotEmpty)for(final row in sub.split('\n')) Text(row,style:_small),
          if(warn!=null) Text(warn,style:_small.copyWith(color:_red)),
        ])),
        const Icon(Icons.chevron_right,size:18,color:Colors.white54)
      ]))));

class BoardDiagram extends StatefulWidget {
  const BoardDiagram({super.key,required this.data,required this.edit,required this.supply,this.din,this.openBox,this.locate,this.startLine});
  final String? startLine;
  final void Function(int,String)? locate;
  final ElectricalDinLayout? din;
  final ValueChanged<ElectricalPoint>? openBox;
  final PanelPlan data;
  final ValueChanged<int> edit;
  final VoidCallback supply;
  @override
  State<BoardDiagram> createState()=>_BoardDiagramState();
}
class _BoardDiagramState extends State<BoardDiagram>{
  bool details=false, cabinet=false;
  late String? focus=widget.startLine;
  Set<String> boxesFor(int i){
    final l=data.lines[i],points=l.pointIds;
    final circuits=data.floor.electricalNetwork?.circuits.where((c)=>c.generatedLineId==l.id).toList()??<ElectricalCircuitRecord>[];
    if(circuits.any((c)=>c.generatedSnapshot==null||c.generatedSnapshot!=ElectricalGeneration.snapshot(data.floor,points)))return {};
    return {for(final c in data.floor.electricalNetwork?.cables??const <ElectricalCableRecord>[])
      if(circuits.any((a)=>a.id==c.circuitId))for(final id in [c.fromPointId,c.toPointId])
        if(data.names.points[id]?.type==ElectricalPointType.junctionBox)id};
  }
  Widget path(int i){
    final l=data.lines[i];
    final problems=data.problems(i);
    final points=l.pointIds;
    final circuits=data.floor.electricalNetwork?.circuits.where((c)=>c.generatedLineId==l.id).toList()??<ElectricalCircuitRecord>[];
    final stale=circuits.any((c)=>c.generatedSnapshot==null ||
      c.generatedSnapshot!=ElectricalGeneration.snapshot(data.floor,points));
    final boxes=boxesFor(i);
    return SoftEntry(key:ValueKey('path-$i'),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      SupplyStrip(key:ValueKey('supply-strip-${l.id}'),plan:data,index:i,slot:placement(i),
        supply:supply,edit:()=>edit(i)),
      const SizedBox(height:6),
      BranchRow(first:true,title:'C${i+1} · ${data.title(i)}',detail:[if(electricalWatts(l.demandWatts)!='—')electricalWatts(l.demandWatts),'Точки · ${points.length}'].join('   /   '),
        icon:Icons.account_tree_outlined,color:_gold,last:points.isEmpty),
      for(final (n,id) in points.indexed)
        BranchRow(key:ValueKey('path-point-$id'),leaf:true,last:n==points.length-1,
          title:data.names.point(id),detail:widget.locate==null?'':'На плане',
          icon:Icons.place_outlined,color:_teal,tap:widget.locate==null?null:()=>widget.locate!(i,id)),
      if(stale)const Text('Состав группы изменился. Проверь связи коробки.',style:TextStyle(color:_red)),
      if(boxes.isNotEmpty && widget.openBox!=null)for(final id in boxes)
        OutlinedButton.icon(key:ValueKey('path-box-$id'),icon:const Icon(Icons.hub_outlined),
          onPressed:()=>widget.openBox!(data.names.points[id]!),label:Text('Соединения · ${data.names.point(id)}')),
      if(circuits.isEmpty)const Text('У группы пока нет автотрассы.',style:_small),
      if(points.any((id)=>data.result.consumers[id]?.estimated==true))const Text('Мощность оценочная',style:_small),
      for(final p in problems)Text(p,style:_small.copyWith(color:_red)),
    ]));
  }
  ElectricalDinLayout? get din=>widget.din;
  ValueChanged<ElectricalPoint>? get openBox=>widget.openBox;
  PanelPlan get data=>widget.data;
  ValueChanged<int> get edit=>widget.edit;
  VoidCallback get supply=>widget.supply;
  String? placement(int i){
    final layout=din;
    if(layout==null)return null;
    final place=i<0?layout.headPlaces[-3-i]:layout.places[i];
    if(place==null)return 'Нет места на рейке';
    final width=i<0?layout.heads[-3-i].width:layout.width(i);
    final product=railProduct(layout,i);
    return ['Рейка ${place.row+1} · ${place.slot+1}${width==1?"":"–${place.slot+width}"}',
      if(product!=null)'${product.brand} ${product.sku}'].join(' · ');
  }
  String head(String? group){
    final idx=din?.heads.indexWhere((h)=>group==null?h.line==null:h.line!=null && h.name==group)??-1;
    return idx<0?'':'\n${placement(-3-idx)}';
  }
  Widget line(int i) {
    final d=data.device(i), l=data.lines[i];
    final rcbo=d?.protection==ElectricalProtection.rcbo;
    final warnings=data.problems(i);
    final net=data.floor.electricalNetwork;
    final circuits=net?.circuits.where((c)=>c.generatedLineId==l.id).toList()??<ElectricalCircuitRecord>[];
    final ids=circuits.map((c)=>c.id).toSet();
    final stale=circuits.any((c)=>c.generatedSnapshot==null ||
      c.generatedSnapshot!=ElectricalGeneration.snapshot(data.floor,l.pointIds));
    final cables=net?.cables.where((c)=>ids.contains(c.circuitId)).toList()??<ElectricalCableRecord>[];
    final boxes=<String>{for(final c in cables)...[c.fromPointId,c.toPointId]}
      .map((id)=>data.names.points[id]).whereType<ElectricalPoint>()
      .where((p)=>p.type==ElectricalPointType.junctionBox).toList();
    var mm=0.0,missing=0;
    for(final cable in cables){
      try{mm+=ElectricalRouteService.measureCable(data.floor,cable).geometricMm;}
      on FormatException{missing++;}
    }
    final model=data.draft.din?.items[l.id];
    final position=placement(i);
    final text=[
      if(position!=null)position,
      if(model!=null && model.matches(l.pointIds) && model.model.isNotEmpty && productOf(model.model)==null) model.model,
      if(rcbo) PanelPlan.differential(d!),
      if(d?.poles!=null) d!.poles!,
      if(d?.breakingKa!=null) rating(d!.breakingKa,' кА'),
      if(d?.cableSectionMm2!=null) rating(d!.cableSectionMm2,' мм²'),
    ];
    final node=_node(code:!details?'${rcbo?"Дифавтомат":"Автомат"} · ${data.label(i)}':
      '${rcbo?"АВДТ":"QF"}${i+1}   ${data.label(i)}   ·   ${l.phase==ElectricalPhase.threePhase?"3Ф":l.phase==ElectricalPhase.unassigned?"Фаза ?":l.phase.name.toUpperCase()}',
      title:'C${i+1} · ${data.title(i)}',
      sub:!details?[if(position!=null)position.split(' · ').take(2).join(' · '),
        if(stale)'Связь изменилась · проверь коробку',
        if(l.pointIds.any((id)=>data.result.consumers[id]?.estimated==true))'Оценочная нагрузка'].join('\n'):
        [if(text.isNotEmpty) text.join(' · '),
        '${electricalWatts(l.demandWatts)}   /   ${data.amps(i)?.toStringAsFixed(2) ?? "—"} А   /   ${l.pointIds.length} точ.',
        if(cables.isNotEmpty && !stale) 'Кабелей · ${cables.length}   /   ${missing>0?"без геометрии · $missing":"${(mm/1000).toStringAsFixed(2)} м без запаса"}',
        if(stale)'Связь изменилась · проверь коробку',
        if(l.pointIds.any((id)=>data.result.consumers[id]?.estimated==true)) 'Нагрузка оценочная',
      ].join('\n'),color:rcbo?_teal:_gold,
      warn:warnings.isEmpty?null:warnings.first,tag:'scheme-line-$i',tap:()=>edit(i));
    if(boxes.isEmpty || openBox==null || stale)return node;
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      node,
      for(final box in boxes) Align(alignment:Alignment.centerLeft,child:TextButton.icon(
        key:ValueKey('scheme-box-$i-${box.id}'),icon:const Icon(Icons.hub_outlined,size:16),
        onPressed:()=>openBox!(box),label:Text('Схема · ${data.names.point(box.id)}',
          overflow:TextOverflow.ellipsis,maxLines:1))),
    ]);
  }
  @override
  Widget build(BuildContext context) {
    final s=data.supply;
    final branches=data.branches.values.toList();
    final count=data.lines.indexed.where((e)=>data.device(e.$1)?.breakerAmps!=null).length;
    final index=data.lines.indexWhere((l)=>l.id==focus);
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      if(din==null)const Text('Однолинейная схема',style:TextStyle(fontSize:19,fontWeight:FontWeight.w700)) else
        Container(padding:const EdgeInsets.all(4),decoration:BoxDecoration(color:const Color(0xff302a25),
          borderRadius:BorderRadius.circular(15),border:Border.all(color:Colors.white12)),child:Row(children:[
            for(final isRack in [true,false])Expanded(child:GestureDetector(
              key:isRack!=cabinet?const ValueKey('cabinet-switch'):null,
              onTap:()=>setState(()=>cabinet=isRack),child:AnimatedContainer(
                duration:MediaQuery.disableAnimationsOf(context)?Duration.zero:const Duration(milliseconds:200),
                height:44,alignment:Alignment.center,decoration:BoxDecoration(color:isRack==cabinet?_gold:Colors.transparent,
                  borderRadius:BorderRadius.circular(11)),child:Text(isRack?'Компоновка':'Схема',
                    style:_strong.copyWith(color:isRack==cabinet?Colors.black:Colors.white70))))),
          ])),
      if(!cabinet&&din!=null)const Padding(padding:EdgeInsets.only(top:10),child:Text('Однолинейная схема',style:_strong)),
      if(!cabinet)Text('Номиналы · $count из ${data.lines.length}   /   УЗО · ${branches.where((b)=>data.shared(b.first)!=null).length}',style:_small),
      const SizedBox(height:8),
      if(cabinet&&din!=null)SoftEntry(child:CabinetView(data,din!,supply:supply,
        links:(i)=>[if(widget.openBox!=null)for(final id in boxesFor(i))
          FilledButton.icon(key:ValueKey('cab-box-$id'),icon:const Icon(Icons.arrow_forward_rounded),
            onPressed:()=>widget.openBox!(data.names.points[id]!),label:Text('Открыть коробку · ${data.names.point(id)}'))],
        open:(i)=>setState((){focus=data.lines[i].id;cabinet=false;}))) else ...[
      if(data.lines.isNotEmpty)...[
        Row(children:[
          Expanded(child:Text(index<0?'Выбери группу, чтобы увидеть её путь':'Путь группы · C${index+1}',style:_small)),
          if(index>=0)TextButton(key:const ValueKey('path-all'),onPressed:()=>setState(()=>focus=null),
            child:const Text('Все группы')),
        ]),
        SingleChildScrollView(scrollDirection:Axis.horizontal,child:Row(children:[
          for(final (i,l) in data.lines.indexed)Padding(padding:const EdgeInsets.only(right:6),
            child:ChoiceChip(key:ValueKey('path-select-$i'),selected:index==i,showCheckmark:false,
              label:ConstrainedBox(constraints:const BoxConstraints(maxWidth:175),
                child:Text('C${i+1} · ${data.title(i)}',maxLines:1,overflow:TextOverflow.ellipsis)),
              onSelected:(on)=>setState(()=>focus=on?l.id:null))),
        ])),
      ],
      if(index>=0)path(index) else ...[
      Align(alignment:Alignment.centerLeft,child:TextButton.icon(key:const ValueKey('board-details'),
        onPressed:()=>setState(()=>details=!details),icon:Icon(details?Icons.unfold_less:Icons.unfold_more),
        label:Text(details?'Кратко':'Токи, кабели и модели'))),
      for(final v in ElectricalGeneration.stale(data.floor,data.result))
        Text(v,style:_small.copyWith(color:_red)),
      const SizedBox(height:12),
      _node(code:'ВВОД',title:'Вводной автомат · ${rating(s.inputBreakerAmps," А")}',
        sub:'${s.phasesCount}Ф   ·   ${rating(s.phasesCount==1?s.phaseVoltageV:s.lineVoltageV," В")}   ·   ${electricalWatts(data.result.demandWatts)}${head(null)}',
        tag:'scheme-supply',color:_gold,tap:supply),
      if(branches.isEmpty) const Padding(padding:EdgeInsets.all(14),child:Text('На плане нет групп нагрузки.')),
      for(final (n,ids) in branches.indexed)
        if(data.shared(ids.first)==null)
          _branch(line(ids.first),last:n==branches.length-1)
        else
          Stack(children:[
            Positioned.fill(child:CustomPaint(painter:_Feeder(n==branches.length-1))),
            Padding(padding:const EdgeInsets.only(left:26),child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
              _node(code:'УЗО   ·   ${data.shared(ids.first)}',
                title:PanelPlan.differential(data.device(ids.first)!),
                sub:'Групп под УЗО · ${ids.length}${head(data.shared(ids.first))}',color:_teal,
                tag:'scheme-rcd-${data.shared(ids.first)}',tap:()=>edit(ids.first)),
              for(final i in ids) _branch(line(i),last:i==ids.last,color:_teal),
            ])),
          ]),
      const SizedBox(height:12),
      const Text('Нажми аппарат для настройки. Прочерк — нет данных.',style:_small),
      ],
      if(!cabinet)const Text('Логическая схема для проверки, без монтажных клемм.',style:_small),
      ],
    ]);
  }
}

class _Feeder extends CustomPainter {
  const _Feeder(this.last);
  final bool last;
  @override
  void paint(Canvas c,Size s){
    final pen=Paint()..color=_gold..strokeWidth=1.6;
    c.drawLine(const Offset(9,0),Offset(9,last?29:s.height),pen);
    c.drawLine(const Offset(9,29),const Offset(26,29),pen);
    c.drawCircle(const Offset(9,29),3,pen);
  }
  @override
  bool shouldRepaint(_Feeder old)=>last!=old.last;
}

class DeviceForm extends StatefulWidget {
  const DeviceForm({super.key,required this.data,required this.index});
  final PanelPlan data;
  final int index;
  @override
  State<DeviceForm> createState()=>_DeviceFormState();
}

class _DeviceFormState extends State<DeviceForm> {
  late final data=widget.data;
  late final i=widget.index;
  late final old=data.device(i);
  late var kind=old?.protection ?? ElectricalProtection.unknown;
  late String? curve=old?.curve, poles=old?.poles, type=old?.rcdType;
  final fields=<String,TextEditingController>{};
  bool updateShared=false;
  String? error;
  @override
  void initState() {
    super.initState();
    for(final e in {'amp':old?.breakerAmps,'ka':old?.breakingKa,'section':old?.cableSectionMm2,
        'limit':old?.adjustedAmpacityAmps,'ma':old?.rcdLeakageMa,'in':old?.rcdRatedAmps}.entries) {
      fields[e.key]=TextEditingController(text:e.value==null?'':rating(e.value));
    }
    fields['group']=TextEditingController(text:old?.rcdId ?? '');
  }
  @override
  void dispose(){
    for(final c in fields.values) { c.dispose(); }
    super.dispose();
  }
  Widget field(String id,String label,{bool name=false})=>TextField(
    key:ValueKey('device-$id'),controller:fields[id],
    keyboardType:name?TextInputType.text:const TextInputType.numberWithOptions(decimal:true),
    decoration:InputDecoration(labelText:label,isDense:true));
  double? read(String key) {
    final raw=fields[key]!.text.trim();
    if(raw.isEmpty)return null;
    final value=double.tryParse(raw.replaceAll(',','.'));
    if(value==null || !value.isFinite || value<=0)throw const FormatException('Укажи положительное число или оставь поле пустым.');
    return value;
  }
  void finish({bool clear=false}) {
    try {
      final shared=kind==ElectricalProtection.groupRcd;
      final diff=kind!=ElectricalProtection.unknown;
      final m=clear?null:ElectricalLineManualDraft(lineId:data.lines[i].id,
        protection:kind,curve:curve,poles:poles,breakingKa:read('ka'),breakerAmps:read('amp'),
        cableSectionMm2:read('section'),adjustedAmpacityAmps:read('limit'),
        rcdId:shared?fields['group']!.text.trim():null,rcdRatedAmps:shared?read('in'):null,
        rcdLeakageMa:diff?read('ma'):null,rcdType:diff?type:null);
      Navigator.pop(context,data.update(i,m,updateShared:updateShared));
    } on FormatException catch(e){setState(()=>error=e.message);}
  }
  Widget choices(List<String> labels,String? value,ValueChanged<String?> select)=>
    Wrap(spacing:6,children:[for(final v in labels) ChoiceChip(label:Text(v),
      showCheckmark:false,selected:v==value,onSelected:(on)=>setState(()=>select(on?v:null)))]);
  @override
  Widget build(BuildContext context) {
    if(data.stale(i)) {
      return SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('У группы ${data.title(i)} изменился состав. Сброс удалит старые ручные настройки линии, включая фазу и закрепление места.'),
        FilledButton(onPressed:()=>finish(clear:true),child:const Text('Сбросить старые настройки')),
        if(error!=null) Text(error!),
      ])));
    }
    final groups=data.branches.values.where((b)=>data.shared(b.first)!=null);
    return SafeArea(child:SingleChildScrollView(padding:EdgeInsets.fromLTRB(16,0,16,14+MediaQuery.viewInsetsOf(context).bottom),
      child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Text('C${i+1} · ${data.title(i)}',style:Theme.of(context).textTheme.titleLarge),
        Text('${electricalWatts(data.lines[i].demandWatts)}   /   ${data.amps(i)?.toStringAsFixed(2) ?? "—"} А   ·   ${data.lines[i].pointIds.map(data.names.point).join(", ")}',style:_small),
        const SizedBox(height:12),
        const Text('Защита линии',style:_strong),
        Wrap(spacing:5,children:[
          for(final v in ElectricalProtection.values)
            ChoiceChip(key:ValueKey('mode-${v.name}'),showCheckmark:false,
              label:Text(switch(v){ElectricalProtection.unknown=>'Автомат',
                ElectricalProtection.groupRcd=>'УЗО + автомат', ElectricalProtection.rcbo=>'Дифавтомат'}),
              selected:kind==v,onSelected:(_)=>setState(()=>kind=v))
        ]),
        Row(children:[Expanded(child:field('amp','Номинал, А')),const SizedBox(width:10),Expanded(child:field('ka','Откл. ток, кА'))]),
        const SizedBox(height:8),
        choices(['B','C','D'],curve,(v)=>curve=v),
        choices(['1P','1P+N','2P','3P','3P+N','4P'],poles,(v)=>poles=v),
        if(kind!=ElectricalProtection.unknown)...[
          const Divider(),const Text('Дифференциальная защита',style:_strong),
          if(kind==ElectricalProtection.groupRcd)...[
            if(groups.isNotEmpty) Wrap(spacing:6,children:[for(final b in groups)
              ActionChip(label:Text(data.shared(b.first)!),onPressed:()=>setState((){
                final m=data.device(b.first)!;
                fields['group']!.text=m.rcdId!;
                fields['in']!.text=m.rcdRatedAmps==null?'':rating(m.rcdRatedAmps);
                fields['ma']!.text=m.rcdLeakageMa==null?'':rating(m.rcdLeakageMa);
                type=m.rcdType;
              }))]),
            field('group','Общее УЗО, например VD1',name:true),
            const SizedBox(height:10),field('in','Номинал УЗО, А'),
          ],
          const SizedBox(height:10),field('ma','Дифференциальный ток, мА'),
          choices(['AC','A','F','B'],type,(v)=>type=v),
          if(kind==ElectricalProtection.groupRcd && data.shared(i)!=null &&
            (data.branches['rcd:${data.shared(i)}']?.length ?? 0)>1)
            CheckboxListTile(contentPadding:EdgeInsets.zero,value:updateShared,
              title:Text('Обновить УЗО ${data.shared(i)} для всех его линий',style:_small),
              onChanged:(v)=>setState(()=>updateShared=v==true)),
        ],
        const Divider(),const Text('Кабель',style:_strong),const SizedBox(height:10),
        Row(children:[Expanded(child:field('section','Сечение, мм²')),const SizedBox(width:10),Expanded(child:field('limit','Доп. ток, А'))]),
        const SizedBox(height:12),
        const Text('Введи данные из проекта и маркировки. Допустимый ток кабеля укажи с учётом условий прокладки. Пустые поля останутся без значения.',style:_small),
        for(final v in data.problems(i)) Text('• $v',style:_small),
        if(error!=null) Text(error!,style:const TextStyle(color:_red)),
        FilledButton(key:const ValueKey('device-save'),onPressed:()=>finish(),child:const Text('Сохранить параметры')),
        if(old!=null) TextButton(onPressed:()=>finish(clear:true),child:const Text('Сбросить защиту и данные кабеля')),
      ])));
  }
}

String _role(ElectricalCorePurpose p)=>switch(p) {
  ElectricalCorePurpose.phase=>'L',ElectricalCorePurpose.neutral=>'N',
  ElectricalCorePurpose.protectiveEarth=>'PE',ElectricalCorePurpose.switchedPhase=>'L′',
  ElectricalCorePurpose.signal=>'Сигнал',ElectricalCorePurpose.shield=>'Экран',
  _=>'?',
};

class JunctionDiagram extends StatefulWidget {
  const JunctionDiagram({super.key,required this.floor,required this.box,required this.draft,
    required this.change,required this.id});
  final FloorPlan floor;
  final String box;
  final ElectricalNetwork draft;
  final String Function(String) id;
  final ValueChanged<ElectricalNetwork> change;
  @override
  State<JunctionDiagram> createState()=>_JunctionDiagramState();
}

class _JunctionDiagramState extends State<JunctionDiagram> {
  late final plan=PanelPlan(widget.floor);
  final selected=<String,ElectricalCoreReference>{};
  bool manual=false;
  String? error;
  int? line, cores;
  String? panel;
  bool adding=false;
  ElectricalNetwork get net=>widget.draft;
  String get box=>widget.box;
  List<ElectricalTerminalRecord> get terminals=>net.terminals.where((t)=>t.junctionPointId==box).toList();
  List<ElectricalCableRecord> get cables=>net.cables.where((c)=>c.fromPointId==box || c.toPointId==box).toList();
  String other(ElectricalCableRecord c)=>c.fromPointId==box?c.toPointId:c.fromPointId;
  String label(String id)=>plan.names.points.containsKey(id)?plan.names.point(id):'Точка удалена';
  @override
  void didUpdateWidget(JunctionDiagram old) {
    super.didUpdateWidget(old);
    final free={for(final c in cables) for(final wire in c.cores) '${c.id}/${wire.id}'}
      ..removeAll(terminals.expand((t)=>t.members.map((r)=>r.key)));
    selected.removeWhere((k,v)=>!free.contains(k));
  }
  void perform(ElectricalNetwork Function() fn) {
    try {
      final next=fn();
      // Keep the new connection visible when the list shrinks after a splice.
      WidgetsBinding.instance.addPostFrameCallback((_){
        if(mounted) Scrollable.ensureVisible(context,alignment:0,duration:const Duration(milliseconds:190));
      });
      setState((){if(selected.isNotEmpty)manual=true;selected.clear();error=null;adding=false;line=null;});
      widget.change(next);
    }on FormatException catch(e){setState(()=>error=e.message);}
  }
  void connect() =>perform((){
    final draft=ElectricalJunctionEditService.copy(net);
    var n=1;
    while(terminals.any((t)=>t.mark=='X$n')) {n++;}
    ElectricalJunctionEditService.createTerminal(widget.floor,draft,id:widget.id('terminal'),
      junctionId:box,mark:'X$n',members:selected.values.toList());
    return draft;
  });
  Widget create() {
    final panels=widget.floor.electricalPoints.where((p)=>p.type==ElectricalPointType.panel).toList();
    final source=panels.length==1?panels.first.id:panel;
    final available=plan.lines.indexed.where((e)=>e.$2.pointIds.every((id)=>
      !net.cables.any((c)=>c.fromPointId==id || c.toPointId==id))).toList();
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      OutlinedButton.icon(key:const ValueKey('box-from-group'),onPressed:()=>setState(()=>adding=!adding),
        icon:Icon(adding?Icons.expand_less:Icons.account_tree_outlined),
        label:Text(adding?'Скрыть выбор':'Завести группу из щита')),
      if(adding)...[
        if(panels.isEmpty) const Text('Сначала поставь щит на плане.')
        else if(available.isEmpty) const Text('Свободных групп нет. Для занятых точек проверь кабели ниже.')
        else ...[
          if(panels.length>1) Wrap(spacing:4,children:[for(final p in panels)
            ChoiceChip(label:Text(label(p.id)),selected:source==p.id,onSelected:(_)=>setState(()=>panel=p.id))]),
          DropdownButton<int>(key:const ValueKey('box-group'),isExpanded:true,
            value:available.any((e)=>e.$1==line)?line:null,hint:const Text('Выбери свободную группу'),
            items:[for(final (i,_) in available) DropdownMenuItem(value:i,
              child:Text('C${i+1} · ${plan.title(i)}',overflow:TextOverflow.ellipsis))],
            onChanged:(v)=>setState(()=>line=v)),
          if(line!=null) Text(plan.lines[line!].pointIds.map(label).join(' · ')),
          if(line!=null && source!=null)...[
            FilledButton.icon(key:const ValueKey('box-auto-connect'),
              onPressed:()=>perform(()=>ElectricalGeneration.forBox(widget.floor,net,
                box:box,sourcePanel:source,line:plan.lines[line!].id)),
              icon:const Icon(Icons.hub_outlined),label:const Text('Соединить автоматически')),
            const Text('Для света сначала свяжи лампы и клавиши на плане. Проходные и перекрёстные войдут в схему автоматически.',style:_small),
            const Divider(),const Text('Вручную · только кабели',style:_strong),
          ],
          const Text('Количество жил в каждом кабеле',style:_small),
          Wrap(spacing:6,children:[for(final v in [2,3,4,5])
            ChoiceChip(label:Text('$v'),selected:cores==v,onSelected:(_)=>setState(()=>cores=v))]),
          const Text('Потолочные трассы от щита до коробки и от неё до точек. Препятствия не проверены. Назначь жилы и клеммы вручную.',style:_small),
          FilledButton(key:const ValueKey('box-create-branch'),onPressed:
            source==null || line==null || cores==null || !available.any((e)=>e.$1==line) ? null :
            ()=>perform(()=>JunctionBranch.create(widget.floor,net,box:box,panel:source,
              cores:cores!,line:plan.lines[line!],title:plan.title(line!),id:widget.id('branch'))),
            child:const Text('Добавить кабели в эскиз')),
        ]
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final used=terminals.expand((t)=>t.members.map((r)=>r.key)).toSet();
    final local=cables;
    final indexed={for(final (i,c) in net.cables.indexed)c.id:'К${i+1}'};
    final number=widget.floor.electricalPoints.where((p)=>p.type==ElectricalPointType.junctionBox).toList().indexWhere((p)=>p.id==box)+1;
    final circuits=net.circuits.where((g)=>local.any((c)=>c.circuitId==g.id));
    String role(ElectricalCableRecord c)=>switch(plan.names.points[other(c)]?.type){
      ElectricalPointType.panel=>'Питание от щита',
      ElectricalPointType.ceilingLight||ElectricalPointType.wallLight=>'Светильник',
      ElectricalPointType.switchPoint=>'Выключатель',
      ElectricalPointType.socket=>'Розетка',
      ElectricalPointType.junctionBox=>'Коробка',
      _=>'Точка',
    };
    final named={for(final c in local) for(final core in c.cores)
      '${c.id}/${core.id}':'${indexed[c.id]}.${core.id}   ${core.mark.isEmpty?_role(core.purpose):core.mark}   ·   ${label(other(c))}'};
    return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      const SizedBox(height:14),
      Text('РК-$number · ${label(box)}',style:Theme.of(context).textTheme.titleMedium),
      for(final g in circuits)Builder(builder:(_){
        final i=plan.lines.indexWhere((l)=>l.id==g.generatedLineId);
        return Text(i<0?g.name:'C${i+1} · ${plan.title(i)} · ${plan.label(i)}',style:_small);
      }),
      if(local.isNotEmpty)const Text('К — кабель на плане. X — клемма в этой коробке.',style:_small),
      for(final warning in ElectricalGeneration.stale(widget.floor,plan.result,
          filter:local.map((c)=>c.circuitId).toSet())) Text(warning,style:_small.copyWith(color:_red)),
      if(local.isEmpty) const Text('Добавь группу щита или создай цепь и кабели ниже.',style:_small),
      if(!manual && local.any((c)=>c.cores.isNotEmpty) && terminals.isNotEmpty)
        BoxTrace(cables:local,terminals:terminals,numbers:indexed,role:role,name:(c)=>label(other(c))),
      if(terminals.isNotEmpty)TextButton.icon(icon:const Icon(Icons.tune),onPressed:()=>setState(()=>manual=!manual),
        label:Text(manual?'Показать схему':'Изменить соединения')),
      if(manual||terminals.isEmpty)...[
      create(),
      for(final t in terminals)
        Container(key:ValueKey('splice-${t.id}'),margin:const EdgeInsets.symmetric(vertical:4),
          decoration:_panel(_teal),padding:const EdgeInsets.fromLTRB(12,2,6,12),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Row(children:[
              Expanded(child:Text('${t.mark.isEmpty?"Клемма":t.mark} · ${t.members.length} жил',style:_strong)),
              IconButton(tooltip:'Разъединить',icon:const Icon(Icons.link_off,size:18),
                onPressed:()=>perform(()=>ElectricalJunctionEditService.copy(net)
                  ..terminals.removeWhere((item)=>item.id==t.id))),
            ]),
            for(final r in t.members) _branch(
              Text(named[r.key] ?? 'Нет жилы · ${r.key}',style:_small.copyWith(color:Colors.white)),
              last:r==t.members.last,color:_teal),
          ])),
      if(local.isNotEmpty)...[
        const Text('Выбери свободные жилы разных кабелей. «?» — назначение не задано. Нажми на кабель ниже для маркировки.',style:_small),
        for(final c in local)
          Container(decoration:_panel(_gold),margin:const EdgeInsets.only(top:6),
            padding:const EdgeInsets.all(10),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
              Text('${indexed[c.id]}   ${c.toPointId==box?"Вход":"Выход"} · ${label(other(c))}',style:_strong),
              Text([net.circuits.where((g)=>g.id==c.circuitId).firstOrNull?.name ?? 'Нет цепи',
                if(c.cableSpec!=null)c.cableSpec!,if(c.description.isNotEmpty)c.description].join(' · '),style:_small),
              Wrap(spacing:5,children:[for(final core in c.cores)
                Builder(builder:(ctx){
                  final ref=ElectricalCoreReference(cableId:c.id,coreId:core.id);
                  final assigned=used.contains(ref.key);
                  final mark=assigned?terminals.firstWhere((t)=>t.members.any((r)=>r.key==ref.key)).mark:'';
                  return FilterChip(key:ValueKey('pin-${ref.key}'),showCheckmark:false,
                    label:Text('${core.id} · ${_role(core.purpose)}${assigned?" → ${mark.isEmpty?"●":mark}":""}'),
                    selected:selected.containsKey(ref.key),
                    onSelected:assigned?null:(on)=>setState((){
                      error=null;
                      if(on){selected[ref.key]=ref;}else{selected.remove(ref.key);}
                    }));
                })]),
            ])),
        if(selected.isNotEmpty)
          FilledButton.icon(key:const ValueKey('box-connect-selected'),icon:const Icon(Icons.link),
            onPressed:selected.length<2?null:connect,label:Text('Соединить · ${selected.length}')),
      ],
      ],
      if(error!=null) Text(error!,style:const TextStyle(color:_red)),
    ]);
  }
}

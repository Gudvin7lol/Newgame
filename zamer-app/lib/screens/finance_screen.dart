import 'dart:math' as math;
import '../widgets/workspace_back.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../models/cost_entry.dart';
import '../services/budget_service.dart';
import 'budget_screen.dart';
import '../services/estimate_service.dart';

const _gold=Color(0xffebc79e), _sage=Color(0xffadc6aa), _rust=Color(0xffe39972);
const _colors=[_gold,_sage,_rust];
const _kinds=['Материалы','Работы','Доставка'];
const _speed=Duration(milliseconds:320);
String _rub(num n){
  final parts=n.toStringAsFixed(2).split('.');
  return parts.first.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+$)'),(m)=>'${m[1]} ')+
    (parts.last=='00'?'':',${parts.last}')+' ₽';
}
String _date(DateTime d)=>'${d.day}.${d.month.toString().padLeft(2,'0')}.${d.year}';
String financeCaption(MeasureProject p){
  final spent=p.costEntries.fold<double>(0,(n,e)=>n+e.signedAmount);
  final limit=p.finance['limit'] as num?;
  return limit==null?'Потрачено  ${_rub(spent)}':'Остаток  ${_rub(limit-spent)}';
}

class ProjectLedger {
  ProjectLedger(this.project);
  final MeasureProject project;
  Map<String,dynamic> get data=>project.finance;
  Map get limits=>data['rooms']??=<String,dynamic>{};
  Map get tags=>data['tags']??=<String,dynamic>{};
  List get upcoming=>data['due']??=[];
  String room(CostEntry e)=>tags[e.reversesId??e.id]?['room']??'';
  int kind(CostEntry e)=>tags[e.reversesId??e.id]?['kind']??e.category.index;
  void pay(Map item,{bool scheduled=false}){
    if(scheduled && !upcoming.contains(item)) return;
    final entry=BudgetService.record(project,category:item['kind']==1?CostCategory.labor:CostCategory.materials,
      description:item['name'],amount:item['amount'],at:scheduled?DateTime.now():DateTime.parse(item['date']));
    tags[entry.id]={'room':item['room'],'kind':item['kind']};
    if(scheduled) upcoming.remove(item);
  }
}

class FinanceScreen extends StatefulWidget {
  const FinanceScreen({super.key,required this.project,required this.onChanged});
  final MeasureProject project;
  final Future<void> Function() onChanged;
  @override
  State<FinanceScreen> createState()=>_FinanceState();
}
class _FinanceState extends State<FinanceScreen> {
  late final book=ProjectLedger(widget.project);
  int tab=0,filter=-1;
  Map<String,String> get rooms=>{
    '':'Общие',
    for(final f in widget.project.floors)
      for(final r in f.roomMetas) '${f.id}/${r.id}':r.name.isEmpty?'Помещение':r.name,
    for(final key in book.limits.keys)
      if(key!='' && !widget.project.floors.any((f)=>f.roomMetas.any((r)=>'${f.id}/${r.id}'==key))) key:'Архив',
  };
  Future<void> save() async {
    setState((){});
    await widget.onChanged();
  }
  Future<void> edit(String mode,{String room='',Map? existing}) async {
    final cap=mode=='budget'||mode=='room', due=mode=='due';
    final prior=mode=='budget'?book.data['limit']:mode=='room'?book.limits[room]:existing?['amount'];
    String raw=prior?.toString()??'',name=existing?['name']??'';
    int kind=existing?['kind']??0;
    var date=existing==null?DateTime.now():DateTime.parse(existing['date']);
    final options=rooms;
    if(existing!=null) room=existing['room'];
    options.putIfAbsent(room,()=>'Архив');
    final accepted=await showModalBottomSheet<bool>(context:context,isScrollControlled:true,
      showDragHandle:true,useSafeArea:true,builder:(ctx)=>StatefulBuilder(builder:(ctx,update){
        final n=double.tryParse(raw.replaceAll(' ','').replaceAll(',','.'));
        final valid=n!=null && n.isFinite && n<=1e12 &&
            (cap?n>=0:n>=.01) && (cap||name.trim().isNotEmpty);
        return SingleChildScrollView(padding:EdgeInsets.fromLTRB(18,0,18,24+MediaQuery.viewInsetsOf(ctx).bottom),
          child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text(cap?(mode=='budget'?'Бюджет проекта':'Зафиксированная смета · ${options[room]}'):due?'Плановый платёж':'Добавить расход',
              style:Theme.of(ctx).textTheme.titleLarge),
            if(!cap) TextFormField(initialValue:name,maxLength:240,decoration:const InputDecoration(labelText:'За что'),onChanged:(v)=>update(()=>name=v)),
            TextFormField(initialValue:raw,autofocus:cap,keyboardType:const TextInputType.numberWithOptions(decimal:true),
              decoration:const InputDecoration(labelText:'Сумма, ₽'),onChanged:(v)=>update(()=>raw=v)),
            if(!cap)...[
              Wrap(spacing:6,children:[for(int i=0;i<3;i++) ChoiceChip(showCheckmark:false,label:Text(_kinds[i]),selected:kind==i,onSelected:(_)=>update(()=>kind=i))]),
              DropdownButton<String>(value:room,isExpanded:true,items:[for(final e in options.entries)
                DropdownMenuItem(value:e.key,child:Text(e.value,overflow:TextOverflow.ellipsis))],onChanged:(v)=>update(()=>room=v!)),
              TextButton.icon(icon:const Icon(Icons.calendar_today_outlined),label:Text(_date(date)),onPressed:()async{
                final d=await showDatePicker(context:ctx,initialDate:date,firstDate:DateTime(1900),lastDate:due?DateTime(2200):DateTime.now());
                if(d!=null && ctx.mounted) update(()=>date=d);
              }),
            ],
            const SizedBox(height:14),
            FilledButton(onPressed:valid?()=>Navigator.pop(ctx,true):null,child:const Text('Сохранить')),
          ]));
      }));
    if(accepted!=true||!mounted) return;
    final amount=double.parse(double.parse(raw.replaceAll(' ','').replaceAll(',','.')).toStringAsFixed(2));
    if(mode=='budget'){
      book.data['limit']=amount;
    }else if(mode=='room'){
      book.limits[room]=amount;
    }else{
      final item={'amount':amount,'name':name.trim(),'room':room,'kind':kind,'date':date.toIso8601String()};
      if(due){
        if(existing!=null) book.upcoming.remove(existing);
        book.upcoming.add(item);
      }else{
        book.pay(item);
        filter=-1;
      }
    }
    await save();
  }
  Future<void> autoEstimate({bool laborFirst=true}) async {
    final p=widget.project;
    final workEstimate=EstimateService.buildWork(p);
    final work=workEstimate.lines;
    final quantityIssues=workEstimate.quantityIssues;
    final norms=EstimateService.consumption(p);
    var materials=EstimateService.buildPurchases(p,norms:norms).lines;
    final rates={for(final l in work) l.key:l.unitPrice};
    final prices={for(final l in materials) l.key:l.unitPrice};
    final savedHints=Map<String,dynamic>.from(book.data['suggestedPrices'] as Map? ?? {});
    final suggested=<String>{for(final l in materials) if(savedHints[l.key]==l.unitPrice)l.key};
    void fillPrices(){
    for(final l in materials){
      if(prices.containsKey(l.key)&&l.unitPrice>0)continue;
      if(l.unitPrice>0){prices[l.key]=l.unitPrice;continue;}
      if((prices[l.key]??0)>0)continue;
      prices[l.key]=0;
      final name=l.name.toLowerCase();
      // Indicative source-unit allowances. Never guess a pack size.
      final size=double.tryParse(l.key.split('|').last.split(' ').first)??1.0;
      final rate=switch(name){
        _ when name.contains('натяжной потолок')=>640,
        _ when name.contains('багет')=>105,
        _ when name.contains('контур коллектора')=>1050,
        _ when name.contains('гидроизоляц')=>180,
        _ when name.contains('стяжки')=>14,
        _ when name.contains('саморез')=>1,
        _ when name.contains('ламинат')=>1200,
        _ when name.contains('подлож')=>110,
        _ when name.contains('плинтус')=>240,
        _ when name.contains('клей')=>34,
        _ when name.contains('затир')=>260,
        _ when name.contains('плитк')=>1650,
        _ when name.contains('краск')=>490,
        _ when name.contains('грунт')=>115,
        _ when name.contains('штукатур')=>23,
        _ when name.contains('шпак')=>45,
        _ when name.contains('профиль')=>170,
        _ when name.contains('гкл')=>300,
        _ when name.contains('труба')=>145,
        _ =>0,
      };
      if(rate>0){prices[l.key]=rate*size;suggested.add(l.key);}
    }
    }
    fillPrices();
    var labor=laborFirst;
    var onlyMissing=false;
    var filterKeys=<String>{};
    Future<bool> editNorms(BuildContext sheet) async {
      final draft={...norms};
      final ok=await showModalBottomSheet<bool>(context:sheet,isScrollControlled:true,useSafeArea:true,
        showDragHandle:true,builder:(c)=>StatefulBuilder(builder:(c,redraw)=>SingleChildScrollView(
        padding:EdgeInsets.fromLTRB(18,0,18,16+MediaQuery.viewInsetsOf(c).bottom),
        child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('Расход на 1 м²',style:Theme.of(c).textTheme.titleLarge),
          const Text('Ориентиры для расчёта. Уточните по упаковке и толщине слоя. Ноль исключает материал. Стяжка и гидроизоляция учитываются по подтверждённым объёмам.'),
          for(final e in EstimateService.allowances.entries)
            Padding(padding:const EdgeInsets.only(top:12),child:TextFormField(initialValue:norms[e.key].toString(),
              decoration:InputDecoration(labelText:e.value.$1,suffixText:e.value.$2,errorText:draft[e.key]!<0?'Проверьте расход':null),
              keyboardType:const TextInputType.numberWithOptions(decimal:true),
              onChanged:(s)=>redraw((){
                final n=double.tryParse(s.replaceAll(',','.'));
                draft[e.key]=n!=null&&n.isFinite&&n>=0&&n<=10000?n:-1;
              }))),
          FilledButton(onPressed:draft.values.any((n)=>n<0)?null:()=>Navigator.pop(c,true),child:const Text('Пересчитать закупки'))
        ]))));
      if(ok!=true)return false;
      norms.addAll(draft);
      materials=EstimateService.buildPurchases(p,norms:norms).lines;
      fillPrices();
      return true;
    }
    final ok=await showModalBottomSheet<bool>(context:context,isScrollControlled:true,
      useSafeArea:true,showDragHandle:true,builder:(ctx)=>StatefulBuilder(builder:(ctx,update){
        final source=labor?work:materials;
        final rows=onlyMissing?source.where((l)=>filterKeys.contains(l.key)).toList():source;
        final values=labor?rates:prices;
        final missing=rates.values.where((v)=>v<=0).length;
        final unknown=materials.where((l)=>prices[l.key]!<=0).length;
        double total(List<EstimateLine> list, Map<String,double> map)=>
          list.fold<double>(0,(n,l)=>n+l.quantity*map[l.key]!);
        final sum=total(work,rates)+total(materials,prices);
        return Padding(padding:EdgeInsets.fromLTRB(16,0,16,12+MediaQuery.viewInsetsOf(ctx).bottom),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Text('Автосмета · ${_rub(sum)}',style:Theme.of(ctx).textTheme.titleLarge),
            if(quantityIssues.isNotEmpty) Text('Часть объёмов не рассчитана: ${quantityIssues.join("; ")}',style:const TextStyle(color:_rust,fontSize:12)),
            Wrap(spacing:8,children:[for(final b in [true,false])
              ChoiceChip(showCheckmark:false,selected:labor==b,label:Text(b?'Работы · $missing без цен':'Материалы · $unknown без цен'),
                onSelected:(_)=>update((){labor=b;onlyMissing=false;}))]),
            Text(labor?'Цена за единицу работы':'≈ Ориентир за единицу покупки. Проверьте цены.',
              style:const TextStyle(color:_gold,fontSize:12)),
            if(MediaQuery.viewInsetsOf(ctx).bottom==0)
            Row(children:[
              if(!labor)TextButton.icon(onPressed:()async{
                if(await editNorms(ctx)&&ctx.mounted)update(()=>onlyMissing=false);
              },icon:const Icon(Icons.tune,size:17),label:const Text('Расход на м²')),
              const Spacer(),
              if(onlyMissing||source.any((l)=>values[l.key]!<=0))
                TextButton(onPressed:()=>update((){
                  onlyMissing=!onlyMissing;
                  filterKeys=source.where((l)=>values[l.key]!<=0).map((l)=>l.key).toSet();
                }),child:Text(onlyMissing?'Все позиции':'Без цены')),
            ]),
            Flexible(child:ListView.builder(key:ValueKey((labor,onlyMissing)),shrinkWrap:true,itemCount:rows.length,itemBuilder:(_,i){
              final l=rows[i];
              return Padding(key:ValueKey(l.key),padding:const EdgeInsets.symmetric(vertical:8),child:Row(children:[
                Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(l.name),Text('${l.quantity.toStringAsFixed(2)} ${l.unit} · ${_rub(l.quantity*values[l.key]!)}',
                    style:const TextStyle(fontSize:12,color:_gold)),
                  if(l.priceKey!=null)Text(l.detail,style:const TextStyle(fontSize:11)),
                ])),
                const SizedBox(width:8),
                SizedBox(width:105,child:TextFormField(initialValue:values[l.key]!>0?values[l.key]!.toString():'',
                  keyboardType:const TextInputType.numberWithOptions(decimal:true),
                  decoration:InputDecoration(isDense:true,suffixText:'₽',hintText:'Цена',
                    prefixText:!labor&&suggested.contains(l.key)?'≈ ':null,
                    errorText:values[l.key]!<=0?'Нет цены':null),
                  onChanged:(v)=>update((){
                    final n=double.tryParse(v.replaceAll(',','.'));
                    values[l.key]=n!=null&&n.isFinite&&n>0&&n<=1e10?n:0;
                    if(!labor)suggested.remove(l.key);
                  }))),
              ]));
            })),
            if(MediaQuery.viewInsetsOf(ctx).bottom==0)const Text('Обновит зафиксированные сметы комнат. Текущий расчёт виден автоматически. Фактические платежи сохранятся.',style:TextStyle(fontSize:12)),
            if(missing+unknown>0||quantityIssues.isNotEmpty)
              TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Сохранить цены без пересчёта')),
            FilledButton(onPressed:sum<=0||missing+unknown>0||quantityIssues.isNotEmpty?null:()=>Navigator.pop(ctx,true),
              child:const Text('Применить смету')),
          ]));
      }));
    if(ok==null||!mounted)return;
    for (final key in rates.keys.where((k) => rates[k]! <= 0)) {
      p.workRates.remove(key);
    }
    for (final key in prices.keys.where((k) => prices[k]! <= 0)) {
      p.unitPrices.remove(key);
    }
    p.workRates.addEntries(rates.entries.where((e)=>e.value>0));
    p.unitPrices.addEntries(prices.entries.where((e)=>e.value>0));
    book.data['consumption']=norms;
    book.data['suggestedPrices']={
      for (final e in savedHints.entries) if (!prices.containsKey(e.key)) e.key:e.value,
      for(final key in suggested)key:prices[key],
    };
    if(!ok){await save();return;}
    final calculated = BudgetService.review(p);
    if(calculated.quantityIssues.isEmpty){
      book.limits..clear()..addAll(calculated.currentRoomCosts);
    }
    await save();
  }

  Future<void> confirm(Map item,bool pay)async{
    final result=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:Text(pay?'Записать в расходы?':'Удалить платёж?'),content:Text('${item["name"]} · ${_rub(item["amount"])}'),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:Text(pay?'Оплачено':'Удалить'))]));
    if(result!=true||!mounted)return;
    if(pay){book.pay(item,scheduled:true);}else{book.upcoming.remove(item);}
    await save();
  }
  void go(int i,[int k=-1])=>setState((){tab=i;filter=k;});
  Widget panel(List<Widget> children)=>Container(margin:const EdgeInsets.only(bottom:12),
    padding:const EdgeInsets.all(14),decoration:BoxDecoration(
      gradient:const LinearGradient(colors:[Color(0xff362f29),Color(0xff231f1b)],begin:Alignment.topLeft,end:Alignment.bottomRight),
      borderRadius:BorderRadius.circular(20),border:Border.all(color:const Color(0xff504439))),
    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:children));
  Widget line(String title,String value,{Color? color})=>Padding(padding:const EdgeInsets.symmetric(vertical:6),
    child:Row(children:[Expanded(child:Text(title)),Flexible(child:Text(value,textAlign:TextAlign.right,style:TextStyle(color:color,fontWeight:FontWeight.w700)))]));
  Widget number(double value)=>TweenAnimationBuilder<double>(duration:const Duration(milliseconds:620),curve:Curves.easeOutCubic,
    tween:Tween(begin:0.0,end:value),builder:(_,v,_)=>FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
      child:Text(_rub(v),style:const TextStyle(fontWeight:FontWeight.bold,fontSize:32))));
  Widget bar(double paid,double plan)=>TweenAnimationBuilder<double>(duration:const Duration(milliseconds:580),
    curve:Curves.easeOutCubic,tween:Tween(begin:0.0,end:plan>0?(paid/plan).clamp(0,1).toDouble():0.0),
    builder:(_,v,_)=>LinearProgressIndicator(value:v,color:paid>plan?_rust:_gold,minHeight:6,borderRadius:BorderRadius.circular(6)));
  @override
  Widget build(BuildContext context){
    final p=widget.project;
    final rows=p.costEntries.toList()..sort((a,b)=>b.at.compareTo(a.at));
    final sums=[0.0,0.0,0.0];
    final byRoom=<String,double>{};
    for(final e in rows){
      sums[book.kind(e)]+=e.signedAmount;
      byRoom.update(book.room(e),(n)=>n+e.signedAmount,ifAbsent:()=>e.signedAmount);
    }
    final paid=sums.reduce((a,b)=>a+b);
    final limit=(book.data['limit'] as num?)?.toDouble();
    final fixedTotal=book.limits.values.fold<double>(0,(n,v)=>n+(v as num).toDouble());
    final hasFixedEstimate=book.limits.isNotEmpty;
    final estimate=BudgetService.review(p);
    final planned=estimate.plannedTotal;
    final hasSuggestedPrices=estimate.suggestedPriceCount>0;
    final currentFullyPriced=estimate.completeEstimate&&!hasSuggestedPrices;
    final due=book.upcoming.cast<Map>().toList()..sort((a,b)=>a['date'].toString().compareTo(b['date'].toString()));
    final names=rooms;
    // Keep spending and calculated items visible even if a room was deleted
    // or a manually scoped job no longer matches an existing room.
    for(final key in {...byRoom.keys,...estimate.currentRoomCosts.keys}){
      names.putIfAbsent(key,()=> 'Архив');
    }
    final visible=rows.where((e)=>filter<0||filter==book.kind(e)).toList();
    final maxIndex=sums.indexOf(sums.reduce((a,b)=>math.max(a,b)));
    Future<void> details()async{
      await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>BudgetScreen(project:p,onChanged:widget.onChanged)));
      if(mounted)setState((){});
    }
    return BackStep(BackLevel.panel,action:filter>=0?()=>go(2):tab!=0?()=>go(0):null,
      child:Scaffold(appBar:AppBar(title:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Финансы'),Text(p.name,maxLines:1,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.bodySmall)]),
      actions:[IconButton(onPressed:details,tooltip:'Подробный расчёт',icon:const Icon(Icons.more_horiz))]),
      body:SafeArea(child:Padding(padding:const EdgeInsets.symmetric(horizontal:12),child:Column(children:[
        Stack(children:[
          AnimatedAlign(alignment:Alignment(-1+tab*2/3,0),duration:_speed,curve:Curves.easeOutCubic,
            child:FractionallySizedBox(widthFactor:.25,child:Container(height:44,decoration:BoxDecoration(color:_gold,borderRadius:BorderRadius.circular(14))))),
          Row(children:[for(int i=0;i<4;i++)Expanded(child:InkWell(onTap:()=>go(i),child:SizedBox(height:44,child:Center(
            child:FittedBox(child:Text(const ['Обзор','Смета','Расходы','Платежи'][i],style:TextStyle(fontSize:13,fontWeight:FontWeight.w600,color:i==tab?Colors.black:Colors.white)))))))])
        ]),
        const SizedBox(height:12),
        Expanded(child:AnimatedSwitcher(duration:_speed,transitionBuilder:(child,a)=>FadeTransition(opacity:a,child:SlideTransition(
          position:Tween(begin:const Offset(0,.045),end:Offset.zero).animate(a),child:child)),
          child:ListView(key:PageStorageKey((tab,filter)),keyboardDismissBehavior:ScrollViewKeyboardDismissBehavior.onDrag,children:[
            if(tab==0)...[
              panel([
                InkWell(onTap:()=>edit('budget'),child:line(limit==null?'Задать бюджет':'Остаток бюджета','Изменить ›',color:_gold)),
                number(limit==null?paid:limit-paid),
                if(limit==null)const Text('Оплачено с начала проекта'),
                const SizedBox(height:12),
                if(limit!=null)bar(paid,limit),
                line('Потрачено',_rub(paid)),if(limit!=null)line('Бюджет',_rub(limit)),
                if(limit!=null&&currentFullyPriced)line('Бюджет минус текущая смета',_rub(limit-planned),color:limit>=planned?_sage:_rust),
                if(limit!=null&&hasFixedEstimate)line('Бюджет минус зафиксированная смета',_rub(limit-fixedTotal),color:limit>=fixedTotal?_sage:_rust)
              ]),
              panel([line('Структура расходов',''),Row(children:[
                GestureDetector(onTap:()=>go(2,maxIndex),child:SizedBox.square(dimension:86,child:TweenAnimationBuilder<double>(
                  tween:Tween(begin:0.0,end:1.0),duration:const Duration(milliseconds:780),curve:Curves.easeOutCubic,
                  builder:(_,v,_)=>CustomPaint(painter:_Ring(sums,v),child:Center(child:Text(paid>0?'${(100*sums[maxIndex]/paid).round()}%':'—',
                    style:TextStyle(color:_colors[maxIndex],fontWeight:FontWeight.bold))))))),
                const SizedBox(width:12),Expanded(child:Column(children:[for(int k=0;k<3;k++)
                  InkWell(onTap:()=>go(2,k),child:line(_kinds[k],_rub(sums[k]),color:_colors[k]))]))
              ])]),
            ],
            if(tab==1)...[
              panel([const Text('Смета по помещениям'),
                Text(currentFullyPriced?'Текущий расчёт по объёмам':'Текущий расчёт · неполные или ориентировочные цены'),
                number(planned),
                line('Оплачено',_rub(paid)),
                line('Остаток по текущему расчёту',currentFullyPriced?_rub(planned-paid):'Не определён'),
                if(hasFixedEstimate)...[
                  line('Зафиксированная смета',_rub(fixedTotal)),
                  line('Остаток по зафиксированной смете',_rub(fixedTotal-paid)),
                ],
                if(estimate.quantityIssues.isNotEmpty) Text('Объёмы требуют проверки: ${estimate.quantityIssues.join("; ")}',style:const TextStyle(color:_rust,fontSize:12)),
                if(!currentFullyPriced)const Text('Не все цены или объёмы подтверждены. Текущий расчёт не является полной сметой.',
                  style:TextStyle(color:_gold,fontSize:12)),

                FilledButton.icon(onPressed:estimate.plannedPositions==0?null:()=>autoEstimate(),
                  icon:const Icon(Icons.auto_awesome_outlined),label:const Text('Автосмета по объёмам')),
                if(estimate.unpricedLabor>0) TextButton.icon(onPressed:()=>autoEstimate(),
                  icon:const Icon(Icons.warning_amber,color:_rust),
                  label:Text('Нет цен на работы (${estimate.unpricedLabor}) · Заполнить')),
                line('Работы',_rub(estimate.plannedLabor)),
                InkWell(onTap:()=>autoEstimate(laborFirst:false),child:line('Материалы · цены ›',_rub(estimate.plannedMaterials),color:_gold)),
                OutlinedButton(onPressed:details,child:Text('Расчёт по объёмам · ${_rub(estimate.plannedTotal)}')),
                if(estimate.unpricedMaterials>0)const Text('Есть материалы без цены. Откройте «Материалы · цены» для расчёта.'),
                if(hasSuggestedPrices)
                  const Text('В расчёте есть ориентировочные цены.',style:TextStyle(color:_gold))]),
              panel([
                const Text('По помещениям · текущий расчёт и факт'),
                const Text('Обновляется из объёмов и цен. Зафиксированная смета меняется только вручную.'),
                for(final e in names.entries)
                  Padding(
                    key:ValueKey('finance-room-${e.key}'),
                    padding:const EdgeInsets.symmetric(vertical:9),
                    child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
                      Text(e.value,style:const TextStyle(fontWeight:FontWeight.w700)),
                      KeyedSubtree(key:ValueKey('finance-current-room-${e.key}'),
                        child:line('Текущий расчёт',estimate.currentRoomCosts.containsKey(e.key)
                          ?_rub(estimate.currentRoomCosts[e.key]!)
                          :'—')),
                      line('Оплачено',_rub(byRoom[e.key]??0)),
                      InkWell(onTap:()=>edit('room',room:e.key),
                        child:line('Зафиксированная смета',
                          book.limits.containsKey(e.key)?'${_rub(book.limits[e.key])} ›':'Задать ›',color:_gold)),
                      if(book.limits.containsKey(e.key))
                        bar(byRoom[e.key]??0,(book.limits[e.key] as num).toDouble()),
                    ]),
                  ),
              ]),
            ],
            if(tab==2)...[
              const Text('Всего оплачено'),number(filter<0?paid:sums[filter]),
              Wrap(spacing:5,children:[for(int i=-1;i<3;i++)ChoiceChip(showCheckmark:false,label:Text(i<0?'Все':_kinds[i]),selected:filter==i,onSelected:(_)=>go(2,i))]),
              line('История расходов','${visible.length} зап.'),
              if(visible.isEmpty)const Text('Здесь появятся оплаченные расходы'),
              for(final e in visible)panel([line(e.description,_rub(e.signedAmount),color:_colors[book.kind(e)]),
                Text('${names[book.room(e)]??"Архив"} · ${_kinds[book.kind(e)]} · ${_date(e.at)}')]),
              TextButton(onPressed:details,child:const Text('Чеки, расценки и отмена расходов')),
            ],
            if(tab==0||tab==3)panel([
              InkWell(onTap:()=>go(3),child:line('Ближайшие платежи','Все · ${due.length} ›',color:_gold)),
              if(due.isEmpty)TextButton(onPressed:()=>edit('due'),child:const Text('Запланировать платёж')),
              for(final item in due.take(tab==0?2:due.length))
                InkWell(onTap:()=>edit('due',existing:item),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  line(item['name'],_rub(item['amount'])),Text('${_date(DateTime.parse(item["date"]))} · ${names[item["room"]]??"Архив"}'),
                  if(tab==3)Row(children:[TextButton(onPressed:()=>confirm(item,true),child:const Text('Оплачено')),
                    const Spacer(),IconButton(onPressed:()=>confirm(item,false),icon:const Icon(Icons.delete_outline))])
                ])),
            ]),
          ]))),
        Padding(padding:const EdgeInsets.symmetric(vertical:8),child:SizedBox(width:double.infinity,height:48,
          child:FilledButton.icon(onPressed:()=>edit(tab==3?'due':tab==1?'budget':'expense'),icon:Icon(tab==1?Icons.edit_outlined:Icons.add),
            label:Text(tab==3?'Добавить платёж':tab==1?'Бюджет проекта':'Добавить расход'))))
      ])))));
  }
}
class _Ring extends CustomPainter {
  _Ring(this.sums,this.t);
  final List<double> sums;
  final double t;
  @override
  void paint(Canvas canvas,Size size){
    final box=(Offset.zero & size).deflate(6);
    final pen=Paint()..style=PaintingStyle.stroke..strokeWidth=10..color=Colors.white12;
    canvas.drawOval(box,pen);
    final total=sums.reduce((a,b)=>a+b);
    if(total<=0)return;
    double start=-math.pi/2;
    for(int i=0;i<3;i++){
      final angle=2*math.pi*sums[i]/total*t;
      canvas.drawArc(box,start,math.max(0.0,angle-.03),false,pen..color=_colors[i]);
      start+=angle;
    }
  }
  @override
  bool shouldRepaint(_Ring old)=>old.t!=t||old.sums!=sums;
}

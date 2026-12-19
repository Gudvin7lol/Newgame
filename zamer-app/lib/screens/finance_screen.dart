import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../models/cost_entry.dart';
import '../services/budget_service.dart';
import 'budget_screen.dart';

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
            Text(cap?(mode=='budget'?'Бюджет проекта':'Смета · ${options[room]}'):due?'Плановый платёж':'Добавить расход',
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
    final planned=book.limits.values.fold<double>(0,(n,v)=>n+(v as num).toDouble());
    final due=book.upcoming.cast<Map>().toList()..sort((a,b)=>a['date'].toString().compareTo(b['date']));
    final names=rooms;
    final visible=rows.where((e)=>filter<0||filter==book.kind(e)).toList();
    final maxIndex=sums.indexOf(sums.reduce((a,b)=>math.max(a,b)));
    final estimate=BudgetService.review(p);
    Future<void> details()async{
      await Navigator.push<void>(context,MaterialPageRoute(builder:(_)=>BudgetScreen(project:p,onChanged:widget.onChanged)));
      if(mounted)setState((){});
    }
    return Scaffold(appBar:AppBar(title:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
      const Text('Финансы'),Text(p.name,style:Theme.of(context).textTheme.bodySmall)]),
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
          child:ListView(key:ValueKey((tab,filter)),children:[
            if(tab==0)...[
              panel([
                InkWell(onTap:()=>edit('budget'),child:line(limit==null?'Задать бюджет':'Остаток бюджета','Изменить ›',color:_gold)),
                number(limit==null?paid:limit-paid),
                if(limit==null)const Text('Оплачено с начала проекта'),
                const SizedBox(height:12),
                if(limit!=null)bar(paid,limit),
                line('Потрачено',_rub(paid)),if(limit!=null)line('Бюджет',_rub(limit)),
                if(limit!=null&&planned>0)line('Бюджет минус смета',_rub(limit-planned),color:limit>=planned?_sage:_rust)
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
              panel([const Text('Смета по помещениям'),number(planned),line('Оплачено',_rub(paid)),line('Остаток по смете',_rub(planned-paid)),
                OutlinedButton(onPressed:details,child:Text('Расчёт по объёмам · ${_rub(estimate.plannedTotal)}')),
                if(!estimate.completeEstimate)const Text('Расчёт по объёмам неполный. Проверьте цены в деталях.')]),
              panel([const Text('По помещениям  ·  факт / смета'),for(final e in names.entries)
                InkWell(onTap:()=>edit('room',room:e.key),child:Padding(padding:const EdgeInsets.symmetric(vertical:9),child:Column(children:[
                  line(e.value,'${_rub(byRoom[e.key]??0)} / ${_rub(book.limits[e.key]??0)} ›'),
                  bar(byRoom[e.key]??0,book.limits[e.key]??0.0)])))]),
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
      ]))));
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

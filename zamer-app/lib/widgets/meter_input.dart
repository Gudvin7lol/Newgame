import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

enum MeterUnit {manual, millimetres, metres}

class MeterButton extends StatelessWidget{
  const MeterButton({super.key,required this.unit,required this.onChanged});
  final MeterUnit unit;
  final ValueChanged<MeterUnit> onChanged;
  static const channel=MethodChannel('ru.zamer/rangefinder');

  Future<void> choose(BuildContext context)async{
    FocusManager.instance.primaryFocus?.unfocus();
    final selected=await showModalBottomSheet<MeterUnit>(context:context,
      isScrollControlled:true,useSafeArea:true,showDragHandle:true,
      builder:(_)=>_MeterSettings(unit));
    if(context.mounted&&selected!=null)onChanged(selected);
  }
  @override Widget build(BuildContext context)=>IconButton(
    tooltip:'Дальномер Bluetooth',onPressed:()=>choose(context),
    icon:Icon(unit==MeterUnit.manual?Icons.bluetooth:Icons.bluetooth_connected,
      color:unit==MeterUnit.manual?null:const Color(0xfff6bd89)));
}

class _MeterSettings extends StatefulWidget{
  const _MeterSettings(this.unit);
  final MeterUnit unit;
  @override State<_MeterSettings> createState()=>_SettingsState();
}
class _SettingsState extends State<_MeterSettings> with WidgetsBindingObserver{
  List<String> names=[];
  @override void initState(){super.initState();WidgetsBinding.instance.addObserver(this);refresh();}
  @override void dispose(){WidgetsBinding.instance.removeObserver(this);super.dispose();}
  @override void didChangeAppLifecycleState(AppLifecycleState state){
    if(state==AppLifecycleState.resumed)refresh();
  }
  Future<void> refresh()async{
    try{
      final items=await MeterButton.channel.invokeListMethod<String>('keyboards');
      if(mounted)setState(()=>names=items??[]);
    }catch(_){if(mounted)setState(()=>names=[]);}
  }
  Future<void> connect()async{
    try{if(await MeterButton.channel.invokeMethod<bool>('settings')==true)return;}catch(_){}
    if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Откройте настройки Bluetooth телефона')));
  }
  @override Widget build(BuildContext context)=>SafeArea(child:SingleChildScrollView(
    padding:const EdgeInsets.fromLTRB(18,0,18,16),child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
      Text('Лазерный дальномер',style:Theme.of(context).textTheme.titleLarge),
      const SizedBox(height:8),
      const Text('Выберите на приборе режим клавиатуры Bluetooth HID. Подключите прибор к телефону и укажите единицу его показаний. Enter записывает размер и переходит к следующему.'),
      const SizedBox(height:8),
      Text(names.isEmpty?'Внешние клавиатуры не обнаружены':'Внешние клавиатуры · ${names.join(", ")}'),
      TextButton.icon(onPressed:connect,icon:const Icon(Icons.bluetooth_searching),label:const Text('Подключить в Android')),
      for(final (u,label) in const [(MeterUnit.manual,'Вручную · мм'),(MeterUnit.millimetres,'Дальномер · 2820 мм'),(MeterUnit.metres,'Дальномер · 2,820 м')])
        ListTile(selected:widget.unit==u,title:Text(label),trailing:Icon(widget.unit==u?Icons.check:Icons.chevron_right),
          onTap:()=>Navigator.pop(context,u)),
    ])));
}

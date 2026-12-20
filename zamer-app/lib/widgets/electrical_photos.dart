import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import '../services/electrical_photos.dart';
import '../services/electrical_job.dart';

Future<void> showSitePhotos(BuildContext context,ElectricalJob job,{String? target})async{
  await Navigator.of(context).push(MaterialPageRoute<void>(builder:(_)=>SiteAlbum(job,target)));
}

class SiteAlbum extends StatefulWidget{
  const SiteAlbum(this.job,this.target,{super.key});
  final ElectricalJob job;
  final String? target;
  @override
  State<SiteAlbum> createState()=>_SiteAlbumState();
}
class _SiteAlbumState extends State<SiteAlbum>{
  late final targets=PhotoTarget.options(widget.job);
  late PhotoTarget target=targets.where((t)=>t.key==widget.target).firstOrNull??targets.first;
  late bool all=widget.target==null;
  SiteArchive? archive;
  List<SitePhoto> photos=[];
  bool busy=false;
  String? error;
  @override
  void initState(){super.initState();load();}
  Future<void> load([Future<void> Function()? task])async{
    if(busy)return;
    setState((){busy=true;error=null;});
    try{
      archive??=await SiteArchive.open(widget.job.floor.id);
      if(task!=null)await task();
      photos=await archive!.list();
    }catch(_){error='Не удалось прочитать или сохранить фото. Проверь доступ и свободную память.';}
    finally{if(mounted)setState(()=>busy=false);}
  }
  Future<void> edit(SitePhoto p)async{
    var value=p.note;
    final next=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Подпись к фото'),content:TextFormField(initialValue:value,
        maxLength:240,maxLines:3,autofocus:true,onChanged:(v)=>value=v,
        decoration:const InputDecoration(hintText:'Например, над дверью до штукатурки')),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,value.trim()),child:const Text('Сохранить'))]));
    if(next!=null&&mounted)await load(()=>archive!.write(p.meta,{...p.data,'note':next}));
  }
  Future<void> remove(SitePhoto p)async{
    final ok=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
      title:const Text('Удалить фото из журнала?'),content:Text(p.label),
      actions:[TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
        TextButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Удалить'))]));
    if(ok==true&&mounted)await load(()async{await p.file.delete();await p.meta.delete();});
  }
  Widget picture(SitePhoto p,{bool full=false})=>Image.file(p.file,cacheWidth:full?2800:800,
    width:double.infinity,height:full?null:170,fit:full?BoxFit.contain:BoxFit.cover,
    errorBuilder:(_,e,s)=>const Center(child:Text('Не удалось показать файл')));
  Widget card(SitePhoto p){
    final current=targets.where((t)=>t.key==p.key).firstOrNull;
    return Card(clipBehavior:Clip.antiAlias,child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
      InkWell(onTap:()=>showDialog<void>(context:context,builder:(ctx)=>Dialog.fullscreen(
        backgroundColor:Colors.black,child:Stack(children:[
          Positioned.fill(child:InteractiveViewer(maxScale:8,child:Center(child:picture(p,full:true)))),
          const SafeArea(child:CloseButton()),
        ]))),child:picture(p)),
      Padding(padding:const EdgeInsets.fromLTRB(12,10,12,0),child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Text(current==null||!p.matches(current)?p.label:current.label,style:const TextStyle(fontWeight:FontWeight.bold)),
        if(current==null||!p.matches(current))const Text('Привязка изменилась или удалена. Фото сохранено.',style:TextStyle(color:Colors.orangeAccent)),
        if(p.note.isNotEmpty)Text(p.note),
      ])),
      Row(children:[
        const SizedBox(width:12),Expanded(child:Text(p.date,style:const TextStyle(fontSize:12))),
        IconButton(tooltip:'Подпись',onPressed:busy?null:()=>edit(p),icon:const Icon(Icons.edit_outlined)),
        IconButton(tooltip:'Поделиться',onPressed:busy?null:()async{
          try{await Share.shareXFiles([XFile(p.file.path)],text:'${p.label} · ${p.date}\n${p.note}');}
          catch(_){if(mounted)setState(()=>error='Не удалось открыть меню отправки');}
        },icon:const Icon(Icons.share_outlined)),
        IconButton(tooltip:'Удалить',onPressed:busy?null:()=>remove(p),icon:const Icon(Icons.delete_outline)),
      ])
    ]));
  }
  @override
  Widget build(BuildContext context){
    final shown=photos.where((p)=>all||p.key==target.key).toList();
    return Scaffold(appBar:AppBar(title:const Text('Фото прокладки')),body:SafeArea(child:ListView.builder(
      padding:const EdgeInsets.all(14),itemCount:shown.length+1,itemBuilder:(_,i){
        if(i>0)return card(shown[i-1]);
        return Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          const Text('Куда прикрепить снимок'),
          DropdownButton<PhotoTarget>(isExpanded:true,value:target,
            items:[for(final t in targets)DropdownMenuItem(value:t,child:Text(t.label,overflow:TextOverflow.ellipsis))],
            onChanged:busy?null:(v)=>setState((){target=v!;all=false;})),
          Row(children:[for(final a in [(ImageSource.camera,'Камера',Icons.photo_camera_outlined),
            (ImageSource.gallery,'Галерея',Icons.photo_library_outlined)])
            Expanded(child:Padding(padding:const EdgeInsets.all(3),child:FilledButton.icon(
              key:ValueKey('capture-${a.$1.name}'),onPressed:busy?null:()=>load(()=>archive!.capture(target,a.$1)),
              icon:Icon(a.$3,size:18),label:FittedBox(child:Text(a.$2)))))]),
          const Text('Фото сохраняются сразу на устройстве. Перед удалением приложения сохрани копии через «Поделиться».',style:TextStyle(fontSize:12,color:Colors.white70)),
          SwitchListTile(contentPadding:EdgeInsets.zero,title:Text('Все фото этажа · ${photos.length}'),
            value:all,onChanged:(v)=>setState(()=>all=v)),
          if(busy)const LinearProgressIndicator(),
          if(error!=null)Text(error!,style:const TextStyle(color:Colors.orangeAccent))
          else if(!busy&&shown.isEmpty)const Text('Пока нет снимков. Добавь общий вид и крупный план с рулеткой.'),
        ]);
      })));
  }
}

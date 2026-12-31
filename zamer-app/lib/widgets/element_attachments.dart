import 'dart:io';
import 'dart:ui' as ui;
import 'dart:math' as math;
import 'package:flutter/services.dart';
import '../services/geometry_service.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../models/models.dart';
import '../design_system/zamer_tokens.dart';

part 'site_journal.dart';

class ElementAttachments extends StatefulWidget {
  const ElementAttachments(this.floor, this.target, this.label, this.onChanged,
      {super.key, this.room});
  final FloorPlan floor;
  final String target, label;
  final RoomMeta? room;
  final Future<void> Function() onChanged;

  @override
  State<ElementAttachments> createState() => _ElementAttachmentsState();
}

class _ElementAttachmentsState extends State<ElementAttachments> {
  ElementFiles get files {
    final room = widget.room;
    return room == null ? widget.floor.attachments[widget.target] ?? ElementFiles()
        : ElementFiles(audio:widget.floor.attachments[widget.target]?.audio,notes: room.notes, paths: room.photoPaths, captions: room.photoCaptions);
  }

  Future<void> _open() async {
    FocusScope.of(context).unfocus();
    final result = await showModalBottomSheet<ElementFiles>(
      context: context, isScrollControlled: true, useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _Journal(widget.label, files),
    );
    if (!mounted || result == null) return;
    final room = widget.room;
    if (room != null) {
      if(result.audio.isEmpty){
        widget.floor.attachments.remove(widget.target);
      }else{
        widget.floor.attachments[widget.target]=ElementFiles(audio:result.audio);
      }
      room.notes = result.notes;
      room.photoPaths..clear()..addAll(result.photoPaths);
      room.photoCaptions..clear()..addAll(result.captions);
    } else if (result.audio.isEmpty && result.notes.isEmpty && result.photoPaths.isEmpty) {
      widget.floor.attachments.remove(widget.target);
    } else {
      widget.floor.attachments[widget.target] = result;
    }
    setState(() {});
    await widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final value = files;
    final count = value.audio.length + value.photoPaths.length + (value.notes.trim().isEmpty ? 0 : 1);
    return Padding(padding: const EdgeInsets.symmetric(vertical: 5),
      child: Material(color: ZamerColors.accent.withValues(alpha:.09),
        borderRadius: BorderRadius.circular(15), clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: _open, key: ValueKey('files-${widget.target}'),
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
            child: Row(children: [
              const Icon(Icons.add_circle_outline, size: 21, color: ZamerColors.accent),
              const SizedBox(width: 9),
              const Expanded(child: Text('Приложения', style: TextStyle(fontWeight:FontWeight.w600))),
              if (value.notes.trim().isNotEmpty) const Icon(Icons.notes_rounded, size:17),
              if (value.photoPaths.isNotEmpty) const Padding(padding:EdgeInsets.only(left:6),
                child:Icon(Icons.photo_outlined, size:17)),
              if (count > 0) Padding(padding:const EdgeInsets.only(left:6),
                child:Text('$count', style:const TextStyle(color:ZamerColors.accent))),
              const Icon(Icons.chevron_right, size:19),
            ])))));
  }
}

class _Journal extends StatefulWidget {
  const _Journal(this.label, this.files);
  final String label;
  final ElementFiles files;
  @override
  State<_Journal> createState() => _JournalState();
}

class _Shot {
  _Shot(this.path, this.caption, {this.pending = false});
  String path, caption;
  bool pending;
}

class _JournalState extends State<_Journal> {
  late String note = widget.files.notes;
  late final shots = <_Shot>[
    for (int i=0; i<widget.files.photoPaths.length; i++)
      _Shot(widget.files.photoPaths[i],
        i<widget.files.captions.length ? widget.files.captions[i] : ''),
  ];
  static const channel=MethodChannel('ru.zamer/journal');
  late final audio=widget.files.audio.toList();
  bool recording=false;
  bool busy = false;
  Future<void> voice()async{
    if(busy)return;
    setState((){busy=true;error=null;});
    try{
      if(recording){
        final path=await channel.invokeMethod<String>('stop');
        if(path!=null){
          final root=await getApplicationDocumentsDirectory();
          final dir=await Directory('${root.path}/zamer_photos/elements').create(recursive:true);
          final saved=await File(path).copy('${dir.path}/${DateTime.now().microsecondsSinceEpoch}.m4a');
          audio.add(saved.path);
          await File(path).delete();
        }
        recording=false;
      }else{
        if(await channel.invokeMethod<bool>('permit')!=true)throw StateError('mic');
        if(mounted){await channel.invokeMethod('start');recording=true;}
      }
    }catch(_){recording=false;error='Запись не получена. Проверь микрофон и доступ к нему.';}
    finally{if(mounted)setState(()=>busy=false);}
  }
  @override
  void dispose(){
    if(recording||audio.isNotEmpty)channel.invokeMethod<void>('release').catchError((Object _){});
    super.dispose();
  }
  Future<void> mark(_Shot shot)async{
    try{
      final annotated=await _annotate(context,shot.path);
      if(annotated!=null&&mounted)setState(()=>shots.insert(0,_Shot(annotated,shot.caption,pending:true)));
    }catch(_){if(mounted)setState(()=>error='Не удалось открыть снимок');}
  }
  String? error;

  Future<void> pick(ImageSource source) async {
    if (busy) return;
    FocusScope.of(context).unfocus();
    setState(() {busy=true; error=null;});
    try {
      final image = await ImagePicker().pickImage(source: source, maxWidth:2048,
        maxHeight:2048, imageQuality:85, requestFullMetadata:false);
      if (image != null && mounted) shots.insert(0, _Shot(image.path, _date(DateTime.now()), pending:true));
    } catch (_) {
      error = 'Не удалось получить фото. Проверь доступ к камере или галерее.';
    } finally {
      if (mounted) setState(() => busy=false);
    }
  }

  Future<void> save() async {
    if (busy) return;
    setState(() {busy=true; error=null;});
    try {
      if (shots.any((shot) => shot.pending)) {
        final root = await getApplicationDocumentsDirectory();
        final dir = await Directory('${root.path}/zamer_photos/elements').create(recursive:true);
        for (final shot in shots.where((s)=>s.pending)) {
          final ext = shot.path.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
          final path = '${dir.path}/${DateTime.now().microsecondsSinceEpoch}.$ext';
          await File(shot.path).copy(path);
          shot.path = path;
          shot.pending = false;
        }
      }
      if (!mounted) return;
      final data = ElementFiles(audio:audio,notes:note.trim(), paths:[for(final s in shots)s.path],
        captions:[for(final s in shots)s.caption.trim()]);
      setState(() => busy=false);
      Navigator.pop(context, data);
    } catch (_) {
      if (mounted) setState(() {busy=false;error='Не удалось сохранить снимок. Проверь свободное место.';});
    }
  }

  void preview(_Shot shot) {
    showDialog<void>(context:context, builder:(ctx)=>Dialog.fullscreen(
      backgroundColor:Colors.black, child:SafeArea(child:Column(children:[
        Align(alignment:Alignment.centerRight,child:CloseButton(onPressed:()=>Navigator.pop(ctx))),
        Expanded(child:InteractiveViewer(minScale:1,maxScale:6,
          child:Center(child:Image.file(File(shot.path),fit:BoxFit.contain,
            errorBuilder:(_,__,___)=>const Text('Снимок недоступен'))))),
        if(shot.caption.trim().isNotEmpty) Padding(padding:const EdgeInsets.all(16),
          child:Text(shot.caption,maxLines:4,overflow:TextOverflow.ellipsis)),
      ]))));
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !busy&&!recording,
    child:SafeArea(top:false,child:Padding(
      padding:EdgeInsets.fromLTRB(18,0,18,14+MediaQuery.viewInsetsOf(context).bottom),
      child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
        Flexible(child:SingleChildScrollView(child:Column(
          crossAxisAlignment:CrossAxisAlignment.stretch,children:[
          Text('Приложения',style:Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height:4),
          Text(widget.label,style:const TextStyle(color:ZamerColors.accent),maxLines:2,
            overflow:TextOverflow.ellipsis),
          const SizedBox(height:14),
          TextFormField(key:const ValueKey('element-note'),initialValue:note,minLines:2,maxLines:6,
            enabled:!busy, keyboardType:TextInputType.multiline,
            decoration:const InputDecoration(labelText:'Заметка',alignLabelWithHint:true),
            onChanged:(v)=>note=v),
          const SizedBox(height:12),
          Row(children:[
            for(final item in const [(ImageSource.camera,Icons.photo_camera_outlined,'Снять'),
                (ImageSource.gallery,Icons.photo_library_outlined,'Галерея')]) ...[
              if(item.$1==ImageSource.gallery)const SizedBox(width:10),
              Expanded(child:OutlinedButton.icon(icon:Icon(item.$2,size:19),
                onPressed:busy||recording?null:()=>pick(item.$1),label:Text(item.$3))),
            ]
          ]),
          TextButton.icon(onPressed:busy?null:voice,icon:Icon(recording?Icons.stop_circle:Icons.mic_none),
            label:Text(recording?'Остановить запись':'Голосовая заметка')),
          for(final clip in audio)ListTile(contentPadding:EdgeInsets.zero,title:Text('Запись ${audio.indexOf(clip)+1}'),
            leading:IconButton(icon:const Icon(Icons.play_arrow),onPressed:busy||recording?null:()async{
              try{await channel.invokeMethod('play',clip);}catch(_){if(mounted)setState(()=>error='Запись недоступна');}
            }),trailing:Wrap(children:[
              IconButton(icon:const Icon(Icons.stop),onPressed:recording?null:()=>channel.invokeMethod('release')),
              IconButton(icon:const Icon(Icons.close),onPressed:busy?null:()=>setState(()=>audio.remove(clip)))
            ])),
          if(error!=null)Text(error!,style:TextStyle(color:Theme.of(context).colorScheme.error)),
          for(final shot in shots)
            Padding(key:ObjectKey(shot),padding:const EdgeInsets.only(top:12),
              child:Row(children:[
                InkWell(onTap:()=>preview(shot), child:ClipRRect(borderRadius:BorderRadius.circular(12),
                  child:Image.file(File(shot.path),width:74,height:78,fit:BoxFit.cover,cacheWidth:240,
                    errorBuilder:(_,__,___)=>const SizedBox(width:74,height:78,child:Icon(Icons.broken_image_outlined))))),
                const SizedBox(width:10),
                Expanded(child:TextFormField(initialValue:shot.caption,enabled:!busy,
                  decoration:const InputDecoration(labelText:'Подпись к фото'),
                  minLines:1,maxLines:3,onChanged:(v)=>shot.caption=v)),
                IconButton(tooltip:'Разметить копию',onPressed:busy||recording?null:()=>mark(shot),icon:const Icon(Icons.draw_outlined,size:19)),
                IconButton(tooltip:'Убрать снимок',onPressed:busy?null:()=>setState(()=>shots.remove(shot)),
                  icon:const Icon(Icons.close_rounded,size:19)),
              ])),
        ]))),
        const SizedBox(height:14),
        FilledButton(key:const ValueKey('save-attachments'),onPressed:busy||recording?null:save,
          child:Text(busy?'Подождите…':'Сохранить приложения')),
      ]),
    )));
}

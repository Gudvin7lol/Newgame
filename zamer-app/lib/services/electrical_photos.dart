import 'dart:convert';
import 'dart:io';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import '../models/models.dart';
import 'electrical_job.dart';

class PhotoTarget {
  const PhotoTarget(this.key,this.label,this.snapshot);
  final String key,label,snapshot;
  static List<PhotoTarget> options(ElectricalJob job)=>[
    PhotoTarget('plan',job.floor.name,''),
    for(final s in job.steps)if(s.cable!=null)PhotoTarget('c:${s.cable}',s.title,s.token),
    for(final p in job.floor.electricalPoints)if(job.boxes.containsKey(p.id))
      PhotoTarget('b:${p.id}','${job.boxes[p.id]} · ${p.label.isEmpty?"Коробка":p.label}',
        jsonEncode([p.xMm,p.yMm,p.heightMm,p.wallId])),
  ];
}

class SitePhoto {
  const SitePhoto(this.meta,this.file,this.data);
  final File meta,file;
  final Map<String,dynamic> data;
  String get label=>data['label'] as String;
  String get key=>data['target'] as String;
  String get note=>data['note'] as String? ??'';
  String get date=>(data['date'] as String).replaceFirst('T',' ').substring(0,16);
  bool matches(PhotoTarget t)=>t.key==key && t.snapshot==data['snapshot'];
}

/// Per-floor archive outside the undo log. Only metadata and paths are read on list.
class SiteArchive{
  SiteArchive(this.dir);
  final Directory dir;
  static Future<SiteArchive> open(String floor)async{
    final root=await getApplicationSupportDirectory();
    final id=base64Url.encode(utf8.encode(floor));
    return SiteArchive(await Directory('${root.path}/electric-photos/p-$id').create(recursive:true));
  }
  File get pending=>File('${dir.path}/pending');
  Future<void> prepare(PhotoTarget target)async{
    await pending.writeAsString(jsonEncode({'target':target.key,'label':target.label,
      'snapshot':target.snapshot,'date':DateTime.now().toIso8601String()}),flush:true);
  }
  Future<void> clear()async{if(await pending.exists())await pending.delete();}
  Future<void> importFile(XFile input)async{
    final record=jsonDecode(await pending.readAsString()) as Map<String,dynamic>;
    final id=DateTime.now().microsecondsSinceEpoch;
    final ext=input.path.split('.').last.toLowerCase();
    final suffix=const {'png','heic','webp','jpeg','jpg'}.contains(ext)?ext:'jpg';
    final out=File('${dir.path}/$id.$suffix');
    final meta=File('${dir.path}/$id.json');
    try{
      await input.saveTo(out.path);
      if(await out.length()==0)throw const FormatException('Пустой файл');
      record['file']='$id.$suffix';
      await write(meta,record);
    }catch(_){if(await out.exists())await out.delete();rethrow;}
    await clear();
  }
  Future<void> write(File meta,Map<String,dynamic> data)async{
    final tmp=File('${meta.path}.tmp');
    await tmp.writeAsString(jsonEncode(data),flush:true);
    await tmp.rename(meta.path);
  }
  Future<List<SitePhoto>> list()async{
    final photos=<SitePhoto>[];
    await for(final f in dir.list(followLinks:false)){
      if(f is! File||!f.path.endsWith('.json'))continue;
      try{
        final data=jsonDecode(await f.readAsString()) as Map<String,dynamic>;
        final name=data['file'] as String;
        if(!RegExp(r'^\d+\.(png|jpe?g|heic|webp)$').hasMatch(name))continue;
        final file=File('${dir.path}/$name');
        if(await file.exists())photos.add(SitePhoto(f,file,data));
      }on FormatException{continue;}on TypeError{continue;}
    }
    return photos..sort((a,b)=>b.meta.path.compareTo(a.meta.path));
  }
  Future<void> capture(PhotoTarget t,ImageSource source)async{
    await prepare(t);
    final input=await ImagePicker().pickImage(source:source,requestFullMetadata:false);
    if(input==null){await clear();return;}
    await importFile(input);
  }
  static Future<void> recover(String floor)async{
    if(!Platform.isAndroid)return;
    final archive=await open(floor);
    if(!await archive.pending.exists())return;
    final response=await ImagePicker().retrieveLostData();
    final input=response.files?.firstOrNull;
    if(input!=null){await archive.importFile(input);}else{await archive.clear();}
  }
}

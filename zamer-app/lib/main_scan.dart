import 'dart:math' as math;
import 'dart:io';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'scan/scan_room.dart';
import 'scan/scan_wall_fit.dart';
import 'scan/scan_contour.dart';
import 'scan/scan_opening.dart';
import 'scan/scan_calibration.dart';
import 'scan/scan_refine.dart';
import 'scan/scan_apartment_screen.dart';
import 'scan/scan_color_view.dart';
import 'scan/scan_mesh_view.dart';
import 'package:flutter/foundation.dart';

void main() => runApp(const MaterialApp(
  debugShowCheckedModeBanner: false,
  home: ScanLab(),
));

class ScanLab extends StatefulWidget {
  const ScanLab({super.key});
  @override
  State<ScanLab> createState() => _ScanLabState();
}

class _ScanLabState extends State<ScanLab> {
  static const channel = MethodChannel('zamer/scan');
  final height = TextEditingController();
  List<ScanPoint> points = [];
  ScanRoom? room;
  ScanRoom? rawRoom;
  RefinedContour? refinedManual, refinedAuto;
  bool useRefined = false;
  double? closureMm;
  Map<int,double> references = {};
  ScanCalibration calibration = const ScanCalibration(1,0,0);
  List<DepthSample> displayCloud = [];
  List<WallCandidate> displayWalls = [];
  List<OpeningObservation> observations = [];
  OpeningFit openingFit = const OpeningFit([],0);
  List<DepthSample> cloud = [];
  List<WallCandidate> candidates = [];
  double? detectedCeiling;
  ContourProposal? proposal;
  List<ScanPoint> manualPoints = [];
  bool automatic = false, hasCapture = false;
  bool estimatedFloor = false;
  bool showCloud = true, showWalls = true;
  bool busy = false, depth = false, is3d = true;
  bool visualCapture = false;
  String? visualPath,visualError;
  int visualFrames=0,visualDepthFrames=0;
  bool fusing=false;
  String? plyPath;
  int plyCount=0;
  String? meshPath;
  int meshFaces=0;
  String? texturePath;
  int textureFaces=0,textureCount=0;
  String? error;

  Future<void> capture() async {
    setState(() { busy = true; error = null; });
    try {
      final result = await channel.invokeMapMethod<String, dynamic>('captureRoom',{'visual':visualCapture});
      if (!mounted || result == null) return;
      final vp=result['visualPath'] as String?;
      final vf=(result['visualFrames'] as num?)?.toInt()??0;
      final vd=(result['visualDepthFrames'] as num?)?.toInt()??0;
      if(vp!=null){
        final prefs=await SharedPreferences.getInstance();
        await prefs.setString('scan.visual.latest',vp);
        await prefs.setInt('scan.visual.frames',vf);
        await prefs.setInt('scan.visual.depthFrames',vd);
      }
      if(!mounted)return;
      setState((){
        if(vp!=null){visualPath=vp;visualFrames=vf;visualDepthFrames=vd;plyPath=null;plyCount=0;meshPath=null;meshFaces=0;texturePath=null;textureFaces=0;textureCount=0;}
        visualError=result['visualError'] as String?;
      });
      final raw = result['corners'] as List;
      if (raw.length < 2 || raw.length.isOdd) {
        throw const FormatException('Некорректный контур');
      }
      final captured = List.generate(raw.length ~/ 2, (i) =>
        ScanPoint((raw[i*2] as num).toDouble(), (raw[i*2+1] as num).toDouble()));
      final rawCloud = (result['cloud'] as List?) ?? [];
      final samples = <DepthSample>[];
      for (var i = 0; i + 2 < rawCloud.length && samples.length < 4000; i += 3) {
        final x = (rawCloud[i] as num).toDouble();
        final y = (rawCloud[i+1] as num).toDouble();
        final z = (rawCloud[i+2] as num).toDouble();
        if (x.isFinite && y.isFinite && z.isFinite) samples.add(DepthSample(x,y,z));
      }
      final rawOpenings = (result['openings'] as List?) ?? [];
      final capturedOpenings = <OpeningObservation>[];
      for (var i=0; i+6<rawOpenings.length && capturedOpenings.length<24; i+=7) {
        double n(int j)=>(rawOpenings[i+j] as num).toDouble();
        if (n(0)!=0 && n(0)!=1) continue;
        capturedOpenings.add(OpeningObservation(n(0)==0?OpeningKind.door:OpeningKind.window,
          DepthSample(n(1),n(2),n(3)),DepthSample(n(4),n(5),n(6))));
      }
      final depthWalls = await compute(findWallCandidates, samples);
      final rawPlanes = (result['wallPlanes'] as List?) ?? [];
      final planeWalls = <WallCandidate>[];
      for (var i=0;i+4<rawPlanes.length;i+=5) {
        double n(int j)=>(rawPlanes[i+j] as num).toDouble();
        final a=ScanPoint(n(0),n(1)),b=ScanPoint(n(2),n(3));
        if (a.isFinite && b.isFinite && n(4).isFinite && n(4)>=850) {
          planeWalls.add(WallCandidate(a,b,35,n(4)));
        }
      }
      final depthProposal = await compute(proposeContour, depthWalls);
      final planeProposal = depthProposal==null ? await compute(proposeContour, planeWalls) : null;
      final proposed = depthProposal ?? planeProposal;
      final walls = depthProposal!=null || planeWalls.isEmpty ? depthWalls : planeWalls;
      final rm = captured.length>=3 ? await compute(refineFromCapture,(captured,samples)) : null;
      final ra = proposed==null ? null : await compute(refineFromCapture,(proposed.corners,samples));
      if (!mounted) return;
      final auto = result['automatic'] == true;
      final closure = (result['closureMm'] as num?)?.toDouble();
      final ceiling = (result['ceilingMm'] as num?)?.toDouble();
      setState(() {
        refinedManual=rm;refinedAuto=ra;useRefined=false;
        closureMm=closure!=null&&closure.isFinite&&closure>=0?closure:null;
        references = {};
        calibration = const ScanCalibration(1,0,0);
        rawRoom = null;
        observations = capturedOpenings;
        estimatedFloor = result['estimatedFloor'] == true;
        openingFit = const OpeningFit([],0);
        manualPoints = captured.length >= 3 ? captured : [];
        proposal = proposed; automatic = auto; hasCapture = true;
        points = auto ? (proposed?.corners ?? []) : manualPoints;
        room = null; depth = result['depthEnabled'] == true;
        cloud = samples; candidates = walls;
        detectedCeiling = ceiling != null && ceiling >= 1800 && ceiling <= 5000 ? ceiling : null;
      });
      rebuild();
      if (auto && proposed == null && mounted) {
        setState(() => error = 'Замкнутый контур не найден. Повторите сканирование или используйте ручные углы.');
      }
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void rebuild() {
    if (points.isEmpty) return;
    try {
      final h = double.tryParse(height.text.replaceAll(',', '.'));
      if (h == null || !h.isFinite || h <= 0) {
        throw const FormatException('Укажите измеренную высоту потолка, мм');
      }
      final original = ScanRoom(points,heightMm:h);
      final refinement=automatic?refinedAuto:refinedManual;
      final raw = useRefined&&refinement!=null?ScanRoom(refinement.corners,heightMm:h):original;
      final fit = ScanCalibration.fit(raw,references);
      final next = fit.room(raw);
      setState(() {
        rawRoom = raw; calibration = fit; room = next;
        displayCloud = cloud.map(fit.sample).toList();
        displayWalls = candidates.map(fit.wall).toList();
        openingFit = fitOpenings(next,observations.map(fit.opening).toList());
        error = null;
      });
    } catch (e) {
      setState(() { room = null; error = e.toString(); });
    }
  }

  Future<void> editReference(int index) async {
    final raw=rawRoom;
    if(raw==null||busy)return;
    var value=(references[index]??room!.walls[index].lengthMm).round().toString();
    final result=await showDialog<String>(context:context,builder:(ctx)=>AlertDialog(
      title:Text('Контрольный размер стены ${index+1}'),
      content:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('Камера: ${raw.walls[index].lengthMm.round()} мм. Измерьте всю стену от угла до угла.'),
        const SizedBox(height:12),
        TextFormField(initialValue:value,autofocus:true,
          keyboardType:const TextInputType.numberWithOptions(decimal:true),
          decoration:const InputDecoration(labelText:'Фактическая длина, мм'),
          onChanged:(v)=>value=v),
      ]),
      actions:[
        if(references.containsKey(index))TextButton(onPressed:()=>Navigator.pop(ctx,'remove'),child:const Text('Удалить')),
        TextButton(onPressed:()=>Navigator.pop(ctx),child:const Text('Отмена')),
        FilledButton(onPressed:()=>Navigator.pop(ctx,value),child:const Text('Применить')),
      ],
    ));
    if(!mounted||result==null)return;
    final next=Map<int,double>.of(references);
    if(result=='remove'){next.remove(index);}else{
      final n=double.tryParse(result.replaceAll(',','.'));
      if(n==null||!n.isFinite||n<100){
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Введите длину в миллиметрах')));
        return;
      }
      next[index]=n;
    }
    try{ScanCalibration.fit(raw,next);}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));return;}
    setState(()=>references=next);
    rebuild();
  }

  @override
  void initState(){super.initState();restoreVisual();}
  Future<void> restoreVisual()async{
    try{
      final prefs=await SharedPreferences.getInstance();
      final p=prefs.getString('scan.visual.latest');
      if(p!=null&&p.endsWith('.zip')&&await File(p).exists()){
        final candidate='${p.substring(0,p.length-4)}_textured.zip';
        final hasTexture=await File(candidate).exists();
        if(!mounted||visualPath!=null)return;
        setState((){
          visualPath=p;visualFrames=prefs.getInt('scan.visual.frames')??0;
          visualDepthFrames=prefs.getInt('scan.visual.depthFrames')??0;
          if(hasTexture){
            texturePath=candidate;
            if(prefs.getString('scan.texture.source')==p){
              textureFaces=prefs.getInt('scan.texture.faces')??0;
              textureCount=prefs.getInt('scan.texture.count')??0;
            }
          }
        });
      }
    }catch(_){}
  }
  Future<void> fuseVisual()async{
    final path=visualPath;
    if(path==null||fusing||busy)return;
    setState(()=>fusing=true);
    try{
      final r=await channel.invokeMapMethod<String,dynamic>('fuseVisual',{'path':path});
      if(!mounted||r==null)return;
      setState((){plyPath=r['path'] as String;plyCount=(r['points'] as num).toInt();});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(
        'Объединено ${r['frames']} кадров · ${r['points']} точек'+(r['saturated']==true?' · достигнут лимит':'') )));
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    finally{if(mounted)setState(()=>fusing=false);}
  }
  Future<void> buildMesh()async{
    final path=visualPath;
    if(path==null||busy||fusing)return;
    setState(()=>fusing=true);
    try{
      final r=await channel.invokeMapMethod<String,dynamic>('meshVisual',{'path':path});
      if(!mounted||r==null)return;
      setState((){meshPath=r['path'] as String;meshFaces=(r['faces'] as num).toInt();});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Сетка: $meshFaces граней · плотная глубина: ${r['denseFrames']} кадров')));
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    finally{if(mounted)setState(()=>fusing=false);}
  }
  Future<void> buildTexture()async{
    final path=visualPath;
    if(path==null||busy||fusing)return;
    setState(()=>fusing=true);
    try{
      final r=await channel.invokeMapMethod<String,dynamic>('textureVisual',{'path':path});
      if(!mounted||r==null)return;
      setState((){texturePath=r['path'] as String;textureFaces=(r['faces'] as num).toInt();textureCount=(r['textures'] as num).toInt();});
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text('Текстуры: $textureCount · $textureFaces граней')));
      final prefs=await SharedPreferences.getInstance();
      await prefs.setInt('scan.texture.faces',textureFaces);
      await prefs.setInt('scan.texture.count',textureCount);
      await prefs.setString('scan.texture.source',path);
    }catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
    finally{if(mounted)setState(()=>fusing=false);}
  }
  Future<void> openTexture()async{
    final path=texturePath;
    if(path==null||busy||fusing)return;
    try{await channel.invokeMethod<void>('viewTexture',{'path':path});}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  Future<void> shareTexture()async{
    final path=texturePath;
    if(path==null)return;
    try{await Share.shareXFiles([XFile(path)],text:'Zamer textured OBJ');}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  Future<void> shareVisual()async{
    final p=visualPath;
    if(p==null||!await File(p).exists()||!mounted)return;
    try{await Share.shareXFiles([XFile(p)],text:'Zamer Scan RGB-D');}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));}
  }
  @override
  void dispose() { height.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Theme(
    data: ThemeData.dark(useMaterial3: true).copyWith(
      scaffoldBackgroundColor: const Color(0xff111a1d),
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff76dcb4),
        brightness: Brightness.dark)),
    child: Scaffold(
      appBar: AppBar(title: const Text('Замер Scan · S11'),actions:[IconButton(tooltip:'Проект квартиры',icon:const Icon(Icons.apartment),onPressed:busy?null:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>const ScanApartmentScreen())))]),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Сканирование комнаты', style: TextStyle(fontSize: 24,
          fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        const Text('Подтвердите зелёную плоскость пола кнопкой «Начать». '
          'Осмотрите стены: синие области показывают найденные плоскости. Для проёмов отметьте два противоположных угла на плоскости стены.'),
        const SizedBox(height: 16),
        TextField(controller: height, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Измеренная высота потолка, мм',
            border: OutlineInputBorder()), onChanged: (_) => rebuild()),
        const SizedBox(height: 12),
        SwitchListTile(title:const Text('Сохранить внешний вид (RGB-D)'),
          subtitle:const Text('Фото и координаты камеры. До 160 кадров, локально. Не готовая 3D-модель.'),
          value:visualCapture,onChanged:busy?null:(v)=>setState(()=>visualCapture=v)),
        if(visualPath!=null)OutlinedButton.icon(onPressed:busy?null:shareVisual,
          icon:const Icon(Icons.archive_outlined),label:Text('Экспорт RGB-D · $visualFrames фото / $visualDepthFrames глубина')),
        if(visualPath!=null)FilledButton.icon(onPressed:busy||fusing||visualDepthFrames==0?null:fuseVisual,
          icon:const Icon(Icons.bubble_chart),label:Text(fusing?'Обработка RGB-D…':'Построить цветное облако')),
        if(visualPath!=null)FilledButton.icon(onPressed:busy||fusing||visualDepthFrames==0?null:buildMesh,
          icon:const Icon(Icons.polyline),label:const Text('Построить 3D-поверхности')),
        if(meshPath!=null)OutlinedButton.icon(onPressed:()=>Navigator.of(context).push(MaterialPageRoute(
          builder:(_)=>ScanMeshView(path:meshPath!))),
          icon:const Icon(Icons.view_in_ar),label:Text('Открыть сетку · $meshFaces граней')),
        if(visualPath!=null)FilledButton.icon(onPressed:busy||fusing||visualDepthFrames==0?null:buildTexture,
          icon:const Icon(Icons.texture),label:const Text('Построить модель с фототекстурами')),
        if(texturePath!=null)FilledButton.icon(onPressed:busy||fusing?null:openTexture,
          icon:const Icon(Icons.view_in_ar),label:const Text('Открыть фотоскан в 3D')),
        if(texturePath!=null)OutlinedButton.icon(onPressed:busy||fusing?null:shareTexture,
          icon:const Icon(Icons.archive_outlined),label:Text(textureCount>0?'Экспорт OBJ + JPEG · $textureCount текстур':'Экспорт OBJ + JPEG')),
        if(texturePath!=null)const Text('В просмотре используется оригинальный цвет фотографий с ограничением разрешения. Исходные фото доступны в ZIP.'),
        if(fusing)const LinearProgressIndicator(),
        if(plyPath!=null)OutlinedButton.icon(onPressed:()=>Navigator.of(context).push(MaterialPageRoute(
          builder:(_)=>ScanColorView(path:plyPath!,count:plyCount))),
          icon:const Icon(Icons.view_in_ar),label:Text('Открыть цветной скан · $plyCount точек')),
        if(visualError!=null)Text(visualError!,style:const TextStyle(color:Colors.orangeAccent)),
        FilledButton.icon(onPressed: busy || fusing ? null : capture,
          icon: const Icon(Icons.view_in_ar), label: Text(busy ? 'Камера открыта' : 'Сканировать камерой')),
        if (error != null) Padding(padding: const EdgeInsets.all(8),
          child: Text(error!, style: const TextStyle(color: Colors.orangeAccent))),
        if (points.isNotEmpty) Text('Получено углов: ${points.length} · '
          '${depth ? "Depth включён" : "Режим плоскостей"}'),
        if (hasCapture) ...[
          if (estimatedFloor) const Text('Уровень пола оценочный. Проверьте высоту и размеры.', style: TextStyle(color: Colors.orangeAccent)),
          if (proposal != null) OutlinedButton(
            onPressed: busy ? null : () {
              setState(() { points = proposal!.corners; automatic = true; room = null; references = {}; useRefined = false; });
              rebuild();
            },
            child: Text('Предложенный контур: ${proposal!.corners.length} углов')),
          if (manualPoints.length >= 3) OutlinedButton(
            onPressed: busy ? null : () {
              setState(() { points = manualPoints; automatic = false; room = null; references = {}; useRefined = false; });
              rebuild();
            },
            child: const Text('Использовать ручные углы')),
          if (automatic && proposal != null) Text('Автоконтур · покрытие стен '
            '${(proposal!.coverage*100).round()}% (не точность измерений)'),
          Text('Облако: ${cloud.length} точек · Стены-кандидаты: ${candidates.length}'),
          if(closureMm!=null)Text('Повторная отметка первого угла: ${closureMm!.round()} мм',
            style:TextStyle(color:closureMm!>30?Colors.orangeAccent:Colors.white70)),
          if((automatic?refinedAuto:refinedManual)!=null)
            SwitchListTile(title:const Text('Уточнить контур по глубине'),
              subtitle:Text('Макс. сдвиг угла: ${(automatic?refinedAuto:refinedManual)!.maxShiftMm.round()} мм. Не показатель точности.'),
              value:useRefined,onChanged:busy?null:(v){
                final old=useRefined;
                final next=automatic?refinedAuto:refinedManual;
                final base=ScanRoom(v&&next!=null?next.corners:points,heightMm:rawRoom?.heightMm??2700);
                try{ScanCalibration.fit(base,references);}catch(e){
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e.toString())));return;
                }
                if(old!=v){setState(()=>useRefined=v);rebuild();}
              }),
          if(points.isNotEmpty&&(automatic?refinedAuto:refinedManual)==null)
            const Text('Недостаточно однозначных данных для уточнения. Исходный контур сохранён.'),
          if (detectedCeiling != null) OutlinedButton(
            onPressed: () { height.text = detectedCeiling!.round().toString(); rebuild(); },
            child: Text('Принять оценку потолка: ${detectedCeiling!.round()} мм')),
          if (cloud.isEmpty && depth) const Text('Недостаточно данных глубины. Используется ручной контур.'),
          SwitchListTile(title: const Text('Показать облако точек'), value: showCloud,
            onChanged: (v) => setState(() => showCloud = v)),
          SwitchListTile(title: const Text('Показать найденные стены'), value: showWalls,
            onChanged: (v) => setState(() => showWalls = v)),
        ],
        if (room != null) ...[
          const SizedBox(height: 16),
          SegmentedButton<bool>(segments: const [
            ButtonSegment(value: false, label: Text('План')),
            ButtonSegment(value: true, label: Text('3D')),
          ], selected: {is3d}, onSelectionChanged: (v) => setState(() => is3d = v.first)),
          SizedBox(height: 300, child: CustomPaint(painter: _RoomPainter(room!, is3d, showCloud ? displayCloud : const [], showWalls ? displayWalls : const [], openingFit.accepted))),
          Text('Площадь: ${room!.areaM2.toStringAsFixed(2)} м² · '
            'Объём: ${room!.volumeM3.toStringAsFixed(2)} м³'),
          const SizedBox(height:16),
          const Text('Контрольные замеры',style:TextStyle(fontSize:18,fontWeight:FontWeight.w600)),
          const Text('Нажмите на стену и введите длину по рулетке или лазеру. Лучше проверить длинную и короткую стены.'),
          if(references.isNotEmpty)...[
            Text('Контрольных размеров: ${references.length} · масштаб: ${((calibration.scale-1)*100).toStringAsFixed(2)}%'),
            Text('Макс. остаточное расхождение: ${calibration.maxResidualMm.toStringAsFixed(1)} мм',
              style:TextStyle(color:calibration.maxResidualMm>20?Colors.orangeAccent:Colors.white70)),
            if(references.length==1)const Text('Один размер корректирует масштаб, но не подтверждает точность других стен.'),
            TextButton(onPressed:(){setState(()=>references={});rebuild();},child:const Text('Сбросить калибровку')),
          ],
          for (var i = 0; i < room!.walls.length; i++)
            ListTile(dense:true,onTap:busy?null:()=>editReference(i),
              title:Text('Стена ${i+1} · ${room!.walls[i].lengthMm.round()} мм'),
              subtitle:Text('Камера: ${rawRoom!.walls[i].lengthMm.round()} мм'+
                (references.containsKey(i)?' · контроль: ${references[i]!.round()} мм':' · нет контроля')),
              trailing:const Icon(Icons.straighten)),
          Text('Проёмы: ${openingFit.accepted.length} · отклонено: ${openingFit.rejected}'),
          for (final o in openingFit.accepted)
            ListTile(dense: true,
              title: Text('${o.kind==OpeningKind.door?"Дверь":"Окно"} · стена ${o.wallIndex+1}'),
              subtitle: Text('От угла ${o.offsetMm.round()} мм · низ ${o.bottomMm.round()} мм'),
              trailing: Text('${o.widthMm.round()} × ${o.heightMm.round()}')),
          FilledButton.icon(onPressed:busy?null:()=>Navigator.of(context).push(MaterialPageRoute(builder:(_)=>ScanApartmentScreen(current:room!,openings:openingFit.accepted))),icon:const Icon(Icons.apartment),label:const Text('Добавить в проект квартиры')),
          const Text('Контур требует проверки рулеткой или дальномером.'),
        ],
      ])),
    ),
  );
}

class _RoomPainter extends CustomPainter {
  final ScanRoom room;
  final bool is3d;
  final List<DepthSample> cloud;
  final List<WallCandidate> candidates;
  final List<ScanOpening> openings;
  _RoomPainter(this.room, this.is3d, this.cloud, this.candidates,this.openings);
  @override
  void paint(Canvas canvas, Size size) {
    Offset project(ScanPoint p, double y) => is3d
      ? Offset((p.x-p.z)*0.866, (p.x+p.z)*0.5-y)
      : Offset(p.x,p.z);
    final floor = room.corners.map((p)=>project(p,0)).toList();
    final top = room.corners.map((p)=>project(p,is3d ? room.heightMm : 0)).toList();
    final all = [...floor,...top];
    final minX = all.map((p)=>p.dx).reduce(math.min);
    final maxX = all.map((p)=>p.dx).reduce(math.max);
    final minY = all.map((p)=>p.dy).reduce(math.min);
    final maxY = all.map((p)=>p.dy).reduce(math.max);
    final scale = math.min(math.max(1.0,size.width-40)/math.max(1.0,maxX-minX),
      math.max(1.0,size.height-40)/math.max(1.0,maxY-minY));
    Offset fit(Offset p) => Offset(size.width/2+(p.dx-(minX+maxX)/2)*scale,
      size.height/2+(p.dy-(minY+maxY)/2)*scale);
    Path polygon(List<Offset> ps) => Path()..addPolygon(ps.map(fit).toList(),true);
    final edge = Paint()..color=const Color(0xff78d8b7)..style=PaintingStyle.stroke..strokeWidth=1.5;
    canvas.drawPath(polygon(floor), Paint()..color=const Color(0xff233a39));
    canvas.drawPath(polygon(floor),edge);
    if (is3d) {
      for (var i=0;i<floor.length;i++) {
        final j=(i+1)%floor.length;
        final wall=polygon([floor[i],floor[j],top[j],top[i]]);
        final length=room.walls[i].lengthMm;
        Offset at(double along,double y){
          final t=along/length;
          final a=room.corners[i], b=room.corners[j];
          return project(ScanPoint(a.x+(b.x-a.x)*t,a.z+(b.z-a.z)*t),y);
        }
        final holes=openings.where((o)=>o.wallIndex==i);
        var solid=wall;
        for(final o in holes){
          final hole=polygon([at(o.offsetMm,o.bottomMm),at(o.endMm,o.bottomMm),
            at(o.endMm,o.topMm),at(o.offsetMm,o.topMm)]);
          solid=Path.combine(PathOperation.difference,solid,hole);
        }
        canvas.drawPath(solid,Paint()..color=const Color(0x3378d8b7));
        canvas.drawPath(solid,edge);
      }
    }
    if(!is3d){
      for(final o in openings){
        final w=room.walls[o.wallIndex], l=w.lengthMm;
        Offset at(double t)=>fit(project(ScanPoint(w.start.x+(w.end.x-w.start.x)*t/l,
          w.start.z+(w.end.z-w.start.z)*t/l),0));
        canvas.drawLine(at(o.offsetMm),at(o.endMm),Paint()
          ..color=o.kind==OpeningKind.door?const Color(0xffedb36f):const Color(0xff75bfff)
          ..strokeWidth=5);
      }
    }
    final dot = Paint()..color=const Color(0x8878D8B7);
    for (final p in cloud) {
      final q = fit(project(ScanPoint(p.x,p.z),p.y));
      if (q.dx >= 0 && q.dx <= size.width && q.dy >= 0 && q.dy <= size.height) {
        canvas.drawCircle(q,1.3,dot);
      }
    }
    final candidate = Paint()..color=const Color(0xffffb85c)..strokeWidth=2.5;
    for (final w in candidates) {
      canvas.drawLine(fit(project(w.start,0)),fit(project(w.end,0)),candidate);
    }
    for (final p in floor) {
      canvas.drawCircle(fit(p),3,Paint()..color=Colors.white);
    }
  }
  @override
  bool shouldRepaint(covariant _RoomPainter oldDelegate) =>
    oldDelegate.room != room || oldDelegate.is3d != is3d ||
    oldDelegate.cloud != cloud || oldDelegate.candidates != candidates || oldDelegate.openings != openings;
}

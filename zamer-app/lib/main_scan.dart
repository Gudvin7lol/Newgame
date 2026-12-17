import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'scan/scan_room.dart';
import 'scan/scan_wall_fit.dart';
import 'scan/scan_contour.dart';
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
  List<DepthSample> cloud = [];
  List<WallCandidate> candidates = [];
  double? detectedCeiling;
  ContourProposal? proposal;
  List<ScanPoint> manualPoints = [];
  bool automatic = false, hasCapture = false;
  bool showCloud = true, showWalls = true;
  bool busy = false, depth = false, is3d = true;
  String? error;

  Future<void> capture() async {
    setState(() { busy = true; error = null; });
    try {
      final result = await channel.invokeMapMethod<String, dynamic>('captureRoom');
      if (!mounted || result == null) return;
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
      final walls = await compute(findWallCandidates, samples);
      final proposed = await compute(proposeContour, walls);
      if (!mounted) return;
      final auto = result['automatic'] == true;
      final ceiling = (result['ceilingMm'] as num?)?.toDouble();
      setState(() {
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
      final next = ScanRoom(points, heightMm: h);
      setState(() { room = next; error = null; });
    } catch (e) {
      setState(() { room = null; error = e.toString(); });
    }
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
      appBar: AppBar(title: const Text('Замер Scan · S4')),
      body: SafeArea(child: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Сканирование комнаты', style: TextStyle(fontSize: 24,
          fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        const Text('Зафиксируйте точку видимого пола для автоматического режима. '
          'Медленно осмотрите все стены и потолок. В ручном режиме отметьте углы по порядку.'),
        const SizedBox(height: 16),
        TextField(controller: height, keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(labelText: 'Измеренная высота потолка, мм',
            border: OutlineInputBorder()), onChanged: (_) => rebuild()),
        const SizedBox(height: 12),
        FilledButton.icon(onPressed: busy ? null : capture,
          icon: const Icon(Icons.view_in_ar), label: Text(busy ? 'Камера открыта' : 'Сканировать камерой')),
        if (error != null) Padding(padding: const EdgeInsets.all(8),
          child: Text(error!, style: const TextStyle(color: Colors.orangeAccent))),
        if (points.isNotEmpty) Text('Получено углов: ${points.length} · '
          '${depth ? "Depth включён" : "Режим плоскостей"}'),
        if (hasCapture) ...[
          if (proposal != null) OutlinedButton(
            onPressed: busy ? null : () {
              setState(() { points = proposal!.corners; automatic = true; room = null; });
              rebuild();
            },
            child: Text('Предложенный контур: ${proposal!.corners.length} углов')),
          if (manualPoints.length >= 3) OutlinedButton(
            onPressed: busy ? null : () {
              setState(() { points = manualPoints; automatic = false; room = null; });
              rebuild();
            },
            child: const Text('Использовать ручные углы')),
          if (automatic && proposal != null) Text('Автоконтур · покрытие стен '
            '${(proposal!.coverage*100).round()}% (не точность измерений)'),
          Text('Облако: ${cloud.length} точек · Стены-кандидаты: ${candidates.length}'),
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
          SizedBox(height: 300, child: CustomPaint(painter: _RoomPainter(room!, is3d, showCloud ? cloud : const [], showWalls ? candidates : const []))),
          Text('Площадь: ${room!.areaM2.toStringAsFixed(2)} м² · '
            'Объём: ${room!.volumeM3.toStringAsFixed(2)} м³'),
          for (var i = 0; i < room!.walls.length; i++)
            ListTile(dense: true, title: Text('Стена ${i+1}'),
              trailing: Text('${room!.walls[i].lengthMm.round()} мм')),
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
  _RoomPainter(this.room, this.is3d, this.cloud, this.candidates);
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
        canvas.drawPath(wall,Paint()..color=const Color(0x3378d8b7));
        canvas.drawPath(wall,edge);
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
    oldDelegate.cloud != cloud || oldDelegate.candidates != candidates;
}

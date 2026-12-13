import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:thermion_flutter/thermion_flutter.dart';

void main() => runApp(const RenderLab());

class RenderLab extends StatelessWidget {
  const RenderLab({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData.dark(useMaterial3: true),
    home: const LabScreen(),
  );
}

class LabScreen extends StatefulWidget {
  const LabScreen({super.key});
  @override
  State<LabScreen> createState() => _LabScreenState();
}

class _LabScreenState extends State<LabScreen> {
  ThermionViewer? _viewer;
  final _log = <String>[];
  String _stage = 'Запуск';
  bool _ready = false;
  bool _failed = false;
  bool _moving = false;
  double _angle = .7;

  void _report(String value) {
    debugPrint('FILAMENT LAB: $value');
    if (!mounted) return;
    setState(() {
      _stage = value;
      _log.add(value);
    });
  }

  Future<T> _step<T>(String name, Future<T> Function() action) async {
    _report(name);
    final result = await action().timeout(const Duration(seconds: 30));
    _report('$name: OK');
    return result;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_start());
    });
  }

  Future<void> _start() async {
    try {
      final bytes = await _step('1/5 GLB: чтение файла', () => rootBundle.load('assets/room.glb'));
      _report('GLB: ${bytes.lengthInBytes} байт');
      final viewer = await _step('2/5 Запуск Filament', () => ThermionFlutterPlugin.createViewer());
      if (!mounted) return;
      setState(() => _viewer = viewer);
      await WidgetsBinding.instance.endOfFrame;
      await _step('3/5 Загрузка геометрии', () => viewer.loadGltf('assets/room.glb'));
      await _step('4/5 Освещение', () => viewer.addDirectLight(
        DirectLight.sun(direction: Vector3(-.5, -1, -.6)),
      ));
      await _step('5/5 Камера', () async {
        final camera = await viewer.getActiveCamera();
        await camera.lookAt(Vector3(6, 4, 7));
      });
      _report('Сцена загружена. Проверьте изображение.');
      if (mounted) setState(() => _ready = true);
    } catch (e, stack) {
      final failedStage = _stage;
      debugPrint('$e\n$stack');
      _report('Ошибка: $failedStage\n$e');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _rotate(double delta) async {
    final viewer = _viewer;
    if (viewer == null || !_ready || _moving) return;
    setState(() => _moving = true);
    try {
      _angle += delta;
      final camera = await viewer.getActiveCamera().timeout(const Duration(seconds: 10));
      await camera.lookAt(Vector3(8 * math.sin(_angle), 4, 8 * math.cos(_angle)))
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      _report('Ошибка камеры: $e');
    } finally {
      if (mounted) setState(() => _moving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('ЗАМЕР / Filament Lab P0.1'),
      actions: [
        IconButton(
          tooltip: 'Копировать диагностику',
          icon: const Icon(Icons.copy),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: _log.join('\n')));
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Диагностика скопирована')),
            );
          },
        ),
      ],
    ),
    body: Column(children: [
      Expanded(child: Stack(children: [
        if (_viewer != null)
          Positioned.fill(child: ThermionWidget(viewer: _viewer!)),
        if (!_ready && !_failed)
          const Center(child: CircularProgressIndicator()),
        if (_failed)
          Positioned.fill(child: ColoredBox(
            color: const Color(0xff17191d),
            child: Center(child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: SelectableText(_stage, textAlign: TextAlign.center),
            )),
          )),
      ])),
      SafeArea(top: false, child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SelectableText(_stage),
          if (_ready) Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            IconButton(onPressed: _moving ? null : () => _rotate(-.35), icon: const Icon(Icons.rotate_left)),
            const Text('5 × 4 × 2,7 м'),
            IconButton(onPressed: _moving ? null : () => _rotate(.35), icon: const Icon(Icons.rotate_right)),
          ]),
        ]),
      )),
    ]),
  );
}

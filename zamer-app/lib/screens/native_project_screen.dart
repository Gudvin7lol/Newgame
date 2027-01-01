import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/models.dart';
import '../renderer3d/native_project_scene.dart';
import '../renderer3d/zamer_scene_geometry.dart';

/// Cashmere Android uses the native project renderer as its primary 3D route.
/// Other builds retain their existing viewport. Never silently fall back.
class NativeProjectScreen extends StatefulWidget {
  const NativeProjectScreen({super.key, required this.floor,
    this.orbitCenter,this.title = '3D', this.onOpen2D, this.onBack, this.onClosed});
  final Offset? orbitCenter;
  final FloorPlan floor;
  final String title;
  final VoidCallback? onOpen2D;
  final VoidCallback? onBack;
  final VoidCallback? onClosed;

  static bool get enabled =>
      const bool.fromEnvironment('ZAMER_NATIVE_PROJECT') &&
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  State<NativeProjectScreen> createState() => _NativeProjectScreenState();
}

class _NativeProjectScreenState extends State<NativeProjectScreen> {
  bool _opening = false;
  String? _error;
  bool _opened = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.floor.walls.isNotEmpty) _open();
    });
  }

  Future<void> _open() async {
    if (_opening) return;
    setState(() { _opening = true; _error = null; });
    try {
      final packet = NativeProjectScene.encode(
        ZamerSceneGeometry.fromFloor(widget.floor),
      );
      final pivot=widget.orbitCenter;
      final data=pivot==null?packet:jsonEncode((jsonDecode(packet) as Map)..['orbitCenter']=[pivot.dx,pivot.dy]);
      final result = await const MethodChannel('ru.zamer/render_lab')
          .invokeMapMethod<String, int>('openProjectPreview', data);
      if (result == null) throw StateError('Пустой ответ движка');
      if (mounted) {
        setState(() => _opened = true);
        final close = widget.onClosed ?? widget.onOpen2D ?? widget.onBack;
        if (close != null) { close(); } else { Navigator.maybePop(context); }
      }
    } catch (e) {
      if (mounted) setState(() => _error = e is PlatformException
          ? e.message ?? e.code : e.toString());
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.floor.walls.isEmpty) {
      return Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Text('Для 3D сначала начерти стены'),
        const SizedBox(height:12),
        FilledButton.icon(onPressed:widget.onOpen2D ?? widget.onClosed ?? () => Navigator.maybePop(context),
          icon:const Icon(Icons.architecture),label:const Text('К плану')),
      ]));
    }
    return Scaffold(
    backgroundColor:const Color(0xff181512),
    appBar: _error==null?null:AppBar(
      title: Text(widget.title),
      leading: widget.onBack == null ? null : BackButton(onPressed: widget.onBack),
      actions: [
        if (widget.onOpen2D != null)
          TextButton(onPressed: widget.onOpen2D, child: const Text('2D')),
      ],
    ),
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if(_error==null)const Text('Подготовка сцены…', style: TextStyle(color: Color(0xffe3c5a2),fontSize:15)),
            const SizedBox(height: 12),
            if (_opening||(_error==null&&!_opened)) const SizedBox(height:2,width:96,child:LinearProgressIndicator(color:Color(0xffe3c5a2)))
            else ...[
              Text(_error ?? (_opened ? '3D закрыт' : 'Открытие проекта'),
                textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(onPressed: _open,
                child: Text(_error == null ? 'Вернуться в 3D' : 'Повторить')),
            ],
          ],
        ),
      ),
    ),
  );
  }
}

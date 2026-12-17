import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/electrical_wall_elevation_service.dart';
import '../services/electrical_plan_dimension.dart';

/// The screen is a projection of the same FloorPlan. All writes are delegated
/// to the parent plan editor, including undo, validation and persistence.
class ElectricalLabElevationScreen extends StatefulWidget {
  const ElectricalLabElevationScreen({super.key, required this.floor,
    this.initialWallId, this.initialSide, this.initialPointId,
    required this.onEditDistance, required this.onEditHeight, required this.onSelect});
  final FloorPlan floor;
  final String? initialWallId, initialPointId;
  final int? initialSide;
  final Future<void> Function(String) onEditDistance, onEditHeight;
  final ValueChanged<String?> onSelect;

  @override
  State<ElectricalLabElevationScreen> createState() => _ElectricalLabElevationScreenState();
}

class _ElectricalLabElevationScreenState extends State<ElectricalLabElevationScreen> {
  final _transform = TransformationController();
  String? _wallId, _pointId;
  int _side = 1;
  bool _axisRoutes = false;
  bool _editing = false;
  List<PlanWall> get _walls => widget.floor.walls.where((w) =>
      !w.demolition && w.projectLayer != ProjectLayer.demolition && !w.isCurved).toList();

  @override
  void initState() {
    super.initState();
    final walls = _walls;
    walls.sort((a,b) => widget.floor.electricalPoints.where((p) => p.wallId == b.id).length
        .compareTo(widget.floor.electricalPoints.where((p) => p.wallId == a.id).length));
    _wallId = walls.any((w) => w.id == widget.initialWallId)
      ? widget.initialWallId : walls.firstOrNull?.id;
    final initial = widget.floor.electricalPoints.where((p) => p.id == widget.initialPointId &&
        p.wallId == _wallId).firstOrNull;
    final first = widget.floor.electricalPoints.where((p) => p.wallId == _wallId).firstOrNull;
    _side = initial?.wallSide ?? widget.initialSide ?? first?.wallSide ?? 1;
    if (_side != -1) _side = 1;
    _pointId = initial?.id;
  }

  @override
  void dispose() { _transform.dispose(); super.dispose(); }

  void _fit() => _transform.value = Matrix4.identity();

  void _select(String? id) {
    setState(() => _pointId = id);
    widget.onSelect(id);
  }

  void _changeWall(String? id) {
    setState(() { _wallId = id; _pointId = null; });
    widget.onSelect(null);
    _fit();
  }

  Future<void> _edit(Future<void> Function(String) action, String id) async {
    if (_editing) return;
    setState(() => _editing = true);
    try { await action(id); }
    finally { if (mounted) setState(() => _editing = false); }
  }

  @override
  Widget build(BuildContext context) {
    ElectricalWallElevationData? data;
    String? issue;
    if (_wallId != null) {
      try { data = ElectricalWallElevationService.build(widget.floor, _wallId!, wallSide: _side); }
      on FormatException catch (e) { issue = e.message; }
    }
    final drawing = data;
    final selected = drawing?.points.where((p) => p.pointId == _pointId).firstOrNull;
    final actual = selected == null ? null : widget.floor.electricalPoints
        .where((p) => p.id == selected.pointId).firstOrNull;
    final dim = actual == null ? null : ElectricalPlanDimension.resolve(widget.floor, actual);
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      appBar: AppBar(title: const Text('Развёртка электрики'), actions: [
        IconButton(key: const ValueKey('lab-elevation-fit'), tooltip: 'Вписать стену',
          onPressed: _fit, icon: const Icon(Icons.fit_screen_outlined)),
        IconButton(tooltip: _axisRoutes ? 'Скрыть трассы по оси' : 'Показать трассы по оси',
          onPressed: () => setState(() => _axisRoutes = !_axisRoutes),
          icon: Icon(Icons.polyline_outlined, color: _axisRoutes ? const Color(0xFFF1AF91) : null)),
      ]),
      body: SafeArea(child: Padding(padding: const EdgeInsets.all(10), child: Column(children: [
        Row(children: [
          Expanded(child: DropdownButtonFormField<String>(
            key: ValueKey('lab-elevation-wall-${_wallId ?? "none"}'),
            initialValue: _wallId, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Стена', isDense: true),
            items: [for (final (i,w) in _walls.indexed) DropdownMenuItem(
              value: w.id, child: Text('Стена ${i+1} · ${w.id}', overflow: TextOverflow.ellipsis))],
            onChanged: _changeWall)),
          const SizedBox(width: 8),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 1, label: Text('А')),
              ButtonSegment(value: -1, label: Text('Б')),
            ],
            selected: {_side}, showSelectedIcon: false,
            onSelectionChanged: (v) {
              setState(() { _side = v.single; _pointId = null; });
              widget.onSelect(null); _fit();
            },
          ),
        ]),
        const SizedBox(height: 8),
        if (drawing != null) Row(children: [
          Expanded(child: Text('${drawing.lengthMm.round()} × ${drawing.heightMm.round()} мм · ${drawing.points.length} точек',
            style: Theme.of(context).textTheme.labelMedium)),
          Text(_side == 1 ? 'А → Б по оси' : 'Б ← А по оси',
            style: Theme.of(context).textTheme.labelSmall),
        ]),
        const SizedBox(height: 6),
        Expanded(child: drawing == null
          ? Center(child: Text(issue ?? 'Нет прямых стен для развёртки'))
          : LayoutBuilder(builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              final painter = ElectricalLabElevationPainter(data: drawing,
                reverse: _side == -1, dark: dark, selectedId: selected?.pointId,
                showAxisRoutes: _axisRoutes);
              return ClipRect(child: InteractiveViewer(
                key: const ValueKey('lab-elevation-viewer'),
                transformationController: _transform, minScale: 1, maxScale: 5,
                boundaryMargin: const EdgeInsets.all(50),
                child: GestureDetector(behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _select(painter.hitPoint(size, d.localPosition)),
                  child: CustomPaint(key: const ValueKey('lab-elevation-drawing'),
                    painter: painter, size: size)),
              ));
            })),
        if (drawing != null && drawing.points.isNotEmpty)
          DropdownButtonFormField<String>(
            key: ValueKey('lab-elevation-point-${selected?.pointId ?? "none"}'),
            initialValue: selected?.pointId, isExpanded: true,
            decoration: const InputDecoration(labelText: 'Электроточка', isDense: true),
            items: [for (final p in drawing.points) DropdownMenuItem(
              value: p.pointId, child: Text(p.label, overflow: TextOverflow.ellipsis))],
            onChanged: _select),
        if (selected != null) ...[
          const SizedBox(height: 6),
          if (dim != null && dim.problem == null)
            Text('${dim.baseName}: ${dim.distanceMm.toStringAsFixed(1)} мм',
              maxLines: 2, overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelSmall),
          Row(children: [
            Expanded(child: OutlinedButton.icon(
              key: const ValueKey('lab-elevation-edit-distance'),
              onPressed: _editing ? null : () => _edit(widget.onEditDistance, selected.pointId),
              icon: const Icon(Icons.straighten, size: 18), label: const Text('Размер'))),
            const SizedBox(width: 8),
            Expanded(child: OutlinedButton.icon(
              key: const ValueKey('lab-elevation-edit-height'),
              onPressed: _editing ? null : () => _edit(widget.onEditHeight, selected.pointId),
              icon: const Icon(Icons.height, size: 18), label: const Text('Высота'))),
          ]),
        ] else if (drawing != null && drawing.points.isEmpty)
          const Text('На этой стороне нет точек.'),
        Text(_axisRoutes ? 'Трассы показаны по оси, не по лицевой поверхности.'
            : 'Размеры по оси и от чистого пола. Чистовую базу уточняй по обмеру.',
          maxLines: 2, overflow: TextOverflow.ellipsis, style: Theme.of(context).textTheme.labelSmall),
        if (drawing != null && drawing.warnings.isNotEmpty)
          TextButton(onPressed: () => showDialog<void>(context: context,
            builder: (c) => AlertDialog(title: const Text('Требует уточнения'),
              content: SingleChildScrollView(child: Text(drawing.warnings.join('\n\n'))),
              actions: [TextButton(onPressed: () => Navigator.pop(c), child: const Text('Закрыть'))])),
            child: Text('Замечания: ${drawing.warnings.length}')),
      ]))),
    );
  }
}

/// Uniform scale in both axes; mirrored face changes only screen orientation.
/// Hit testing uses exactly the same projection as the drawing.
class ElectricalLabElevationPainter extends CustomPainter {
  const ElectricalLabElevationPainter({required this.data, required this.reverse,
    required this.dark, this.selectedId, this.showAxisRoutes = false});
  final ElectricalWallElevationData data;
  final bool reverse, dark, showAxisRoutes;
  final String? selectedId;

  double scaleFor(Size size) => math.min(
      math.max(1.0, size.width - 92) / data.lengthMm,
      math.max(1.0, size.height - 110) / data.heightMm);

  Rect wallBounds(Size size) {
    final scale = scaleFor(size);
    return Rect.fromCenter(center: Offset(size.width / 2, size.height / 2),
      width: data.lengthMm * scale, height: data.heightMm * scale);
  }

  Offset project(Size size, double u, double z) {
    final rect = wallBounds(size), scale = scaleFor(size);
    return Offset(rect.left + (reverse ? data.lengthMm - u : u) * scale,
      rect.bottom - z * scale);
  }

  String? hitPoint(Size size, Offset at) {
    String? id;
    var best = 22.0;
    for (final p in data.points) {
      final distance = (at - project(size, p.uMm, p.zMm)).distance;
      if (distance <= best) { id = p.pointId; best = distance; }
    }
    return id;
  }

  void _text(Canvas canvas, String label, Offset center, Color color,
      {double fontSize = 10, Color? bg, double maxWidth = 160}) {
    final t = TextPainter(text: TextSpan(text: label, style: TextStyle(
      fontSize: fontSize, color: color, fontWeight: FontWeight.w600)),
      textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')..layout(maxWidth: maxWidth);
    final at = center - Offset(t.width / 2, t.height / 2);
    if (bg != null) canvas.drawRRect(RRect.fromRectAndRadius(
      (at & Size(t.width,t.height)).inflate(3), const Radius.circular(3)), Paint()..color = bg);
    t.paint(canvas, at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final bg = dark ? const Color(0xFF202326) : const Color(0xFFF8F7F4);
    final wall = dark ? const Color(0xFF33373A) : const Color(0xFFE7E3DC);
    final ink = dark ? const Color(0xFFF1EDE5) : const Color(0xFF2C3034);
    final accent = dark ? const Color(0xFFFFC28C) : const Color(0xFF945123);
    final grid = Paint()..color = ink.withValues(alpha: .13)..strokeWidth = .7;
    final outline = Paint()..color = ink.withValues(alpha: .65)..strokeWidth = 1..style = PaintingStyle.stroke;
    final measure = Paint()..color = accent..strokeWidth = 1.1;
    canvas.drawRect(Offset.zero & size, Paint()..color = bg);
    final r = wallBounds(size), k = scaleFor(size);
    Offset at(double u, double z) => project(size,u,z);
    canvas.drawRect(r, Paint()..color = wall);
    for (var z = 500.0; z < data.heightMm; z += 500) {
      canvas.drawLine(at(0,z), at(data.lengthMm,z), grid);
    }
    canvas.drawRect(r, outline);
    for (final o in data.openings) {
      final rect = Rect.fromPoints(at(o.fromUMm,o.bottomMm), at(o.toUMm,o.topMm));
      canvas.drawRect(rect, Paint()..color = bg);
      canvas.drawRect(rect, outline);
      if (rect.width > 40) _text(canvas, o.kind, rect.center, ink, maxWidth: rect.width - 8);
    }
    if (showAxisRoutes) {
      final route = Paint()..color = const Color(0xFF79B6DD)..strokeWidth = 1.8;
      for (final s in data.segments) {
        canvas.drawLine(at(s.fromUMm,s.fromZMm),at(s.toUMm,s.toZMm),route);
      }
    }
    for (final p in data.points) {
      final pos = at(p.uMm,p.zMm);
      final isSelected = p.pointId == selectedId;
      // Screen marker remains visible at fit scale; nominal frame geometry is unchanged.
      canvas.drawCircle(pos, isSelected ? 15 : 10, Paint()..color = accent.withValues(alpha: isSelected ? .25 : .10));
      final count = p.moduleCount;
      final pitch = p.modulePitchMm.isFinite && p.modulePitchMm > 0 ? p.modulePitchMm : 71.0;
      final length = (count - 1) * pitch + 80;
      final rect = Rect.fromCenter(center: pos,
        width: math.max(16.0, (p.frameVertical ? 80 : length) * k),
        height: math.max(16.0, (p.frameVertical ? length : 80) * k));
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(2)), Paint()..color = bg);
      canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(2)),
        Paint()..color = accent..style = PaintingStyle.stroke..strokeWidth = isSelected ? 2 : 1);
      for (var i = 0; i < count; i++) {
        final delta = (i - (count - 1) / 2) * pitch;
        final center = p.frameVertical ? at(p.uMm,p.zMm+delta) : at(p.uMm+delta,p.zMm);
        canvas.drawCircle(center, math.max(1.5, math.min(3.0, 24*k)), Paint()..color = accent);
      }
    }
    void tick(Offset p) => canvas.drawLine(p + const Offset(-3,3), p + const Offset(3,-3), measure);
    final fullY = r.top - 19;
    canvas.drawLine(Offset(r.left,fullY), Offset(r.right,fullY),measure);
    tick(Offset(r.left,fullY)); tick(Offset(r.right,fullY));
    _text(canvas, '${data.lengthMm.round()} мм', Offset(r.center.dx,fullY), accent,bg:bg);
    _text(canvas, reverse ? 'Б' : 'А', Offset(r.left,r.bottom+10),ink);
    _text(canvas, reverse ? 'А' : 'Б', Offset(r.right,r.bottom+10),ink);
    final overallHeightX = r.left - 19;
    canvas.drawLine(Offset(overallHeightX,r.top),Offset(overallHeightX,r.bottom),measure);
    tick(Offset(overallHeightX,r.top)); tick(Offset(overallHeightX,r.bottom));
    canvas.save();
    canvas.translate(overallHeightX-9,r.center.dy);
    canvas.rotate(-math.pi/2);
    _text(canvas,'${data.heightMm.round()} мм',Offset.zero,ink,bg:bg);
    canvas.restore();
    final selected = data.points.where((p) => p.pointId == selectedId).firstOrNull;
    if (selected != null) {
      final pos = at(selected.uMm,selected.zMm);
      final start = at(0,0);
      final y = r.bottom + 27;
      canvas.drawLine(start, Offset(start.dx,y),measure);
      canvas.drawLine(pos, Offset(pos.dx,y),measure);
      canvas.drawLine(Offset(start.dx,y),Offset(pos.dx,y),measure);
      tick(Offset(start.dx,y)); tick(Offset(pos.dx,y));
      _text(canvas,'${selected.uMm.round()} мм · ось',Offset((start.dx+pos.dx)/2,y),accent,bg:bg);
      final x = r.right + 19;
      canvas.drawLine(pos,Offset(x,pos.dy),measure);
      canvas.drawLine(Offset(x,pos.dy),Offset(x,r.bottom),measure);
      canvas.drawLine(Offset(r.right,r.bottom),Offset(x,r.bottom),measure);
      tick(Offset(x,pos.dy)); tick(Offset(x,r.bottom));
      canvas.save();
      canvas.translate(x+9,(pos.dy+r.bottom)/2);
      canvas.rotate(-math.pi/2);
      _text(canvas,'h ${selected.zMm.round()} мм',Offset.zero,accent,bg:bg);
      canvas.restore();
      _text(canvas,selected.label,Offset(r.center.dx,r.bottom+45),ink,bg:bg);
    }
  }

  @override
  bool shouldRepaint(covariant ElectricalLabElevationPainter oldDelegate) => true;
}

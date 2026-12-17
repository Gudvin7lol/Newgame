import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/electrical_frame_geometry.dart';

/// Edits a detached point. The caller owns persistence and undo.
class ElectricalPointProperties extends StatefulWidget {
  const ElectricalPointProperties({
    super.key,
    required this.point,
    required this.circuits,
    this.floor,
  });
  final ElectricalPoint point;
  final List<String> circuits;
  /// Optional lab validation, against current project without writing it.
  final FloorPlan? floor;
  @override
  State<ElectricalPointProperties> createState() =>
      _ElectricalPointPropertiesState();
}

class _ElectricalPointPropertiesState extends State<ElectricalPointProperties> {
  late final ElectricalPoint draft;
  late final TextEditingController label, circuit, power, height, pitch;
  String? error;
  bool get canMount =>
      draft.isWallDevice || draft.type == ElectricalPointType.junctionBox;
  bool get canFrame => const {
    ElectricalPointType.socket,
    ElectricalPointType.switchPoint,
    ElectricalPointType.tvSocket,
    ElectricalPointType.dataSocket,
    ElectricalPointType.frame,
  }.contains(widget.point.type);

  @override
  void initState() {
    super.initState();
    draft = ElectricalPoint.fromJson(widget.point.toJson());
    label = TextEditingController(text: draft.label);
    circuit = TextEditingController(text: draft.circuit);
    power = TextEditingController(text: draft.powerW.toString());
    height = TextEditingController(text: draft.heightMm.toString());
    pitch = TextEditingController(text: draft.modulePitchMm.toString());
    if (canFrame && draft.modules.isEmpty) {
      draft.modules.add(switch (draft.type) {
        ElectricalPointType.switchPoint => ElectricalModuleType.switch1,
        ElectricalPointType.tvSocket => ElectricalModuleType.tv,
        ElectricalPointType.dataSocket => ElectricalModuleType.data,
        _ => ElectricalModuleType.socket220,
      });
    }
  }

  @override
  void dispose() {
    for (final c in [label, circuit, power, height, pitch]) {
      c.dispose();
    }
    super.dispose();
  }

  void save() {
    final watts = double.tryParse(power.text.replaceAll(',', '.'));
    final h = double.tryParse(height.text.replaceAll(',', '.'));
    if (watts == null ||
        !watts.isFinite ||
        watts < 0 ||
        h == null ||
        !h.isFinite ||
        h < 0) {
      setState(
        () => error = 'Высота и мощность должны быть неотрицательными числами.',
      );
      return;
    }
    if (canFrame) {
      final p = double.tryParse(pitch.text.replaceAll(',', '.'));
      if (p == null || !p.isFinite || p < 40 || p > 150) {
        setState(() => error = 'Межосевое расстояние: от 40 до 150 мм.');
        return;
      }
      draft.modulePitchMm = p;
    }
    draft.label = label.text.trim();
    draft.circuit = circuit.text
        .trim(); // Blank is unassigned, never an implicit group.
    draft.powerW = watts;
    if (!canMount) draft.heightMm = h;
    if (canFrame) {
      draft.type = draft.modules.length > 1
          ? ElectricalPointType.frame
          : switch (draft.modules.single) {
              ElectricalModuleType.switch1 ||
              ElectricalModuleType.switch2 => ElectricalPointType.switchPoint,
              ElectricalModuleType.tv => ElectricalPointType.tvSocket,
              ElectricalModuleType.data => ElectricalPointType.dataSocket,
              _ => ElectricalPointType.socket,
            };
    }
    if (widget.floor != null) {
      final issue = ElectricalFrameGeometry.placementIssue(widget.floor!, draft) ??
          ElectricalFrameGeometry.conflictWithFrames(widget.floor!, draft);
      if (issue != null) {
        setState(() => error = issue);
        return;
      }
    }
    Navigator.pop(context, draft);
  }

  Widget _framePreview() {
    final value = double.tryParse(pitch.text.replaceAll(',', '.'));
    if (value == null || !value.isFinite || value < 40 || value > 150) {
      return const Text('Введите корректный шаг для чертежа.');
    }
    final preview = ElectricalPoint.fromJson(draft.toJson())
      ..modulePitchMm = value;
    if (preview.modules.length > 1) preview.type = ElectricalPointType.frame;
    else if (preview.modules.isNotEmpty) {
      preview.type = switch (preview.modules.single) {
        ElectricalModuleType.switch1 || ElectricalModuleType.switch2 => ElectricalPointType.switchPoint,
        ElectricalModuleType.tv => ElectricalPointType.tvSocket,
        ElectricalModuleType.data => ElectricalPointType.dataSocket,
        _ => ElectricalPointType.socket,
      };
    }
    final width = 2 * ElectricalFrameGeometry.halfWidthMm(preview);
    final height = 2 * ElectricalFrameGeometry.halfHeightMm(preview);
    final issue = ElectricalFrameGeometry.placementIssue(widget.floor!, preview) ??
        ElectricalFrameGeometry.conflictWithFrames(widget.floor!, preview);
    return Container(
      key: const ValueKey('electrical-frame-preview'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(12),
        color: Theme.of(context).colorScheme.surfaceContainerHighest),
      child: Column(children: [
        Text('${_mm(width)} × ${_mm(height)} мм',
          key: const ValueKey('electrical-frame-preview-size'),
          style: Theme.of(context).textTheme.titleMedium),
        const Text('Номинальный габарит · 80 мм на механизм'),
        const SizedBox(height: 8),
        SizedBox(height: 144, width: double.infinity,
          child: CustomPaint(painter: _FramePreviewPainter(preview, width, height,
              Theme.of(context).colorScheme))),
        Text(preview.modules.length > 1
          ? 'Межосевой шаг: ${_mm(value)} мм' : 'Центр механизма'),
        if (issue != null) Padding(padding: const EdgeInsets.only(top: 8),
          child: Text(issue, key: const ValueKey('electrical-frame-preview-issue'),
            style: TextStyle(color: Theme.of(context).colorScheme.error)))
        else const Text('По номинальному габариту конфликтов не найдено.'),
        const Text('Проверь размеры и совместимость по каталогу производителя.',
          textAlign: TextAlign.center),
      ]),
    );
  }

  String _mm(double n) => n.toStringAsFixed(3).replaceFirst(RegExp(r'\.?0+
    final groups =
        widget.circuits
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .72,
        child: SafeArea(
          child: Column(
            children: [
              ListTile(
                title: const Text('Свойства точки'),
                subtitle: Text(widget.point.type.label),
                trailing: IconButton(
                  tooltip: 'Закрыть без сохранения',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  children: [
                    TextField(
                      key: const ValueKey('point-label'),
                      controller: label,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Подпись',
                        hintText: 'Например: у рабочего стола',
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      key: const ValueKey('point-circuit'),
                      controller: circuit,
                      decoration: InputDecoration(
                        labelText: 'Группа / линия',
                        hintText: 'Без группы',
                        helperText: 'Выберите существующую или введите новую',
                        suffixIcon: groups.isEmpty
                            ? null
                            : PopupMenuButton<String>(
                                tooltip: 'Выбрать существующую группу',
                                icon: const Icon(Icons.expand_more),
                                onSelected: (value) =>
                                    setState(() => circuit.text = value),
                                itemBuilder: (_) => [
                                  for (final group in groups)
                                    PopupMenuItem(
                                      value: group,
                                      child: Text(group),
                                    ),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (!canMount)
                      TextField(
                        key: const ValueKey('point-height'),
                        controller: height,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Центр над чистым полом',
                          suffixText: 'мм',
                        ),
                      ),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Нагрузка'),
                      subtitle: Text('${power.text} Вт'),
                      children: [
                        TextField(
                          key: const ValueKey('point-power'),
                          controller: power,
                          onChanged: (_) => setState(() => error = null),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Мощность подключённого прибора',
                            suffixText: 'Вт',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                    if (canFrame)
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Состав рамки'),
                        initiallyExpanded: widget.floor != null,
                        subtitle: Text('${draft.modules.length} мест'),
                        children: [
                          TextField(
                            key: const ValueKey('point-module-pitch'),
                            controller: pitch,
                            onChanged: (_) => setState(() => error = null),
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Межосевое расстояние',
                              suffixText: 'мм',
                              helperText: '71 мм по умолчанию. Уточни по рамке производителя.',
                            ),
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<int>(
                            key: const ValueKey('point-module-count'),
                            initialValue: draft.modules.length
                                .clamp(1, 5)
                                .toInt(),
                            decoration: const InputDecoration(
                              labelText: 'Количество мест',
                            ),
                            items: [
                              for (var i = 1; i <= 5; i++)
                                DropdownMenuItem(value: i, child: Text('$i')),
                            ],
                            onChanged: (n) {
                              if (n == null) return;
                              setState(() {
                                while (draft.modules.length < n) {
                                  draft.modules.add(
                                    ElectricalModuleType.socket220,
                                  );
                                }
                                while (draft.modules.length > n) {
                                  draft.modules.removeLast();
                                }
                              });
                            },
                          ),
                          for (var i = 0; i < draft.modules.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child:
                                  DropdownButtonFormField<ElectricalModuleType>(
                                    key: ValueKey('point-module-$i'),
                                    initialValue: draft.modules[i],
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      labelText: 'Место ${i + 1}',
                                    ),
                                    items: [
                                      for (final type
                                          in ElectricalModuleType.values)
                                        DropdownMenuItem(
                                          value: type,
                                          child: Text(type.label),
                                        ),
                                    ],
                                    onChanged: (v) {
                                      if (v != null)
                                        setState(() => draft.modules[i] = v);
                                    },
                                  ),
                            ),
                          if (draft.modules.length > 1)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: draft.frameVertical,
                              title: const Text('Вертикальная рамка'),
                              onChanged: (v) =>
                                  setState(() => draft.frameVertical = v),
                            ),
                          if (widget.floor != null) _framePreview(),
                          const SizedBox(height: 12),
                        ],
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    FilledButton(
                      key: const ValueKey('point-save'),
                      onPressed: save,
                      child: const Text('Сохранить точку'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
), '');

  @override
  Widget build(BuildContext context) {
    final groups =
        widget.circuits
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * .72,
        child: SafeArea(
          child: Column(
            children: [
              ListTile(
                title: const Text('Свойства точки'),
                subtitle: Text(widget.point.type.label),
                trailing: IconButton(
                  tooltip: 'Закрыть без сохранения',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  children: [
                    TextField(
                      key: const ValueKey('point-label'),
                      controller: label,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Подпись',
                        hintText: 'Например: у рабочего стола',
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      key: const ValueKey('point-circuit'),
                      controller: circuit,
                      decoration: InputDecoration(
                        labelText: 'Группа / линия',
                        hintText: 'Без группы',
                        helperText: 'Выберите существующую или введите новую',
                        suffixIcon: groups.isEmpty
                            ? null
                            : PopupMenuButton<String>(
                                tooltip: 'Выбрать существующую группу',
                                icon: const Icon(Icons.expand_more),
                                onSelected: (value) =>
                                    setState(() => circuit.text = value),
                                itemBuilder: (_) => [
                                  for (final group in groups)
                                    PopupMenuItem(
                                      value: group,
                                      child: Text(group),
                                    ),
                                ],
                              ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    if (!canMount)
                      TextField(
                        key: const ValueKey('point-height'),
                        controller: height,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Центр над чистым полом',
                          suffixText: 'мм',
                        ),
                      ),
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Нагрузка'),
                      subtitle: Text('${power.text} Вт'),
                      children: [
                        TextField(
                          key: const ValueKey('point-power'),
                          controller: power,
                          onChanged: (_) => setState(() => error = null),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          decoration: const InputDecoration(
                            labelText: 'Мощность подключённого прибора',
                            suffixText: 'Вт',
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                    ),
                    if (canFrame)
                      ExpansionTile(
                        tilePadding: EdgeInsets.zero,
                        title: const Text('Состав рамки'),
                        subtitle: Text('${draft.modules.length} мест'),
                        children: [
                          TextField(
                            key: const ValueKey('point-module-pitch'),
                            controller: pitch,
                            keyboardType: const TextInputType.numberWithOptions(
                              decimal: true,
                            ),
                            decoration: const InputDecoration(
                              labelText: 'Межосевое расстояние',
                              suffixText: 'мм',
                              helperText: '71 мм по умолчанию. Уточни по рамке производителя.',
                            ),
                          ),
                          const SizedBox(height: 10),
                          DropdownButtonFormField<int>(
                            key: const ValueKey('point-module-count'),
                            initialValue: draft.modules.length
                                .clamp(1, 5)
                                .toInt(),
                            decoration: const InputDecoration(
                              labelText: 'Количество мест',
                            ),
                            items: [
                              for (var i = 1; i <= 5; i++)
                                DropdownMenuItem(value: i, child: Text('$i')),
                            ],
                            onChanged: (n) {
                              if (n == null) return;
                              setState(() {
                                while (draft.modules.length < n) {
                                  draft.modules.add(
                                    ElectricalModuleType.socket220,
                                  );
                                }
                                while (draft.modules.length > n) {
                                  draft.modules.removeLast();
                                }
                              });
                            },
                          ),
                          for (var i = 0; i < draft.modules.length; i++)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child:
                                  DropdownButtonFormField<ElectricalModuleType>(
                                    key: ValueKey('point-module-$i'),
                                    initialValue: draft.modules[i],
                                    isExpanded: true,
                                    decoration: InputDecoration(
                                      labelText: 'Место ${i + 1}',
                                    ),
                                    items: [
                                      for (final type
                                          in ElectricalModuleType.values)
                                        DropdownMenuItem(
                                          value: type,
                                          child: Text(type.label),
                                        ),
                                    ],
                                    onChanged: (v) {
                                      if (v != null)
                                        setState(() => draft.modules[i] = v);
                                    },
                                  ),
                            ),
                          if (draft.modules.length > 1)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              value: draft.frameVertical,
                              title: const Text('Вертикальная рамка'),
                              onChanged: (v) =>
                                  setState(() => draft.frameVertical = v),
                            ),
                          const SizedBox(height: 12),
                        ],
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    FilledButton(
                      key: const ValueKey('point-save'),
                      onPressed: save,
                      child: const Text('Сохранить точку'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FramePreviewPainter extends CustomPainter {
  const _FramePreviewPainter(this.point, this.widthMm, this.heightMm, this.colors);
  final ElectricalPoint point;
  final double widthMm, heightMm;
  final ColorScheme colors;
  @override
  void paint(Canvas canvas, Size size) {
    final sx = (size.width - 30) / widthMm;
    final sy = (size.height - 30) / heightMm;
    final scale = (sx < sy ? sx : sy).clamp(.01, 1.5).toDouble();
    final center = size.center(Offset.zero);
    final rect = Rect.fromCenter(center: center, width: widthMm * scale,
      height: heightMm * scale);
    final edge = Paint()..color = colors.primary..style = PaintingStyle.stroke..strokeWidth = 1.4;
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(5)), edge);
    for (var i = 0; i < point.modules.length; i++) {
      final delta = (i - (point.modules.length - 1) / 2) * point.modulePitchMm * scale;
      final at = center + (point.frameVertical ? Offset(0, -delta) : Offset(delta, 0));
      canvas.drawCircle(at, 24 * scale, edge);
      final cross = Paint()..color = colors.onSurface.withValues(alpha: .55)..strokeWidth = .8;
      canvas.drawLine(at - const Offset(4,0), at + const Offset(4,0), cross);
      canvas.drawLine(at - const Offset(0,4), at + const Offset(0,4), cross);
      final tp = TextPainter(text: TextSpan(text: '${i+1}', style:
        TextStyle(color: colors.onSurface, fontSize: 10)), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, at + Offset(-tp.width/2, -tp.height-5));
    }
    final marker = Paint()..color = colors.primary..strokeWidth = 1;
    canvas.drawLine(center-const Offset(5,0),center+const Offset(5,0),marker);
    canvas.drawLine(center-const Offset(0,5),center+const Offset(0,5),marker);
  }
  @override
  bool shouldRepaint(covariant _FramePreviewPainter oldDelegate) => true;
}

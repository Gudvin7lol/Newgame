import 'package:flutter/material.dart';

import '../models/electrical_design_draft.dart';
import '../models/models.dart';

import '../services/electrical_load_presets.dart';
export '../services/electrical_load_presets.dart';

class ElectricalConsumerDraftEditor extends StatefulWidget {
  const ElectricalConsumerDraftEditor({
    super.key, required this.point, this.initial,
  });
  final ElectricalPoint point;
  final ElectricalConsumerDraft? initial;

  @override
  State<ElectricalConsumerDraftEditor> createState() =>
      _ElectricalConsumerDraftEditorState();
}

class _ElectricalConsumerDraftEditorState
    extends State<ElectricalConsumerDraftEditor> {
  late final TextEditingController watts, demand, room, line;
  late ElectricalConsumerKind kind;
  String? presetId, error;
  bool estimated = false;
  bool dedicated = false, wet = false, critical = false, threePhase = false;

  @override
  void initState() {
    super.initState();
    final saved = widget.initial;
    estimated = saved?.estimated ?? false;
    presetId = ElectricalDeviceCatalog.find(saved?.catalogId)?.id;
    kind = saved?.kind ?? ElectricalConsumerKind.unknown;
    dedicated = saved?.isDedicated ?? false;
    wet = saved?.isWetZone ?? false;
    critical = saved?.isNonSwitchable ?? false;
    threePhase = saved?.threePhase ?? false;
    watts = TextEditingController(
      text: saved?.installedWatts?.toString() ?? '');
    demand = TextEditingController(
      text: saved?.demandFactor?.toString() ?? '');
    room = TextEditingController(text: saved?.roomId ?? '');
    line = TextEditingController(text: saved?.lockedLineId ?? '');
  }

  @override
  void dispose() {
    for (final c in [watts, demand, room, line]) {
      c.dispose();
    }
    super.dispose();
  }

  void choosePreset(String? id) {
    final preset = ElectricalDeviceCatalog.find(id);
    if (preset == null) return;
    setState(() {
      estimated = true;
      presetId = id;
      kind = preset.kind;
      watts.text = preset.watts.toString();
      demand.text = preset.factor.toString();
      dedicated = preset.dedicated;
      wet = preset.wet;
      critical = preset.critical;
      threePhase = preset.threePhase;
      error = null;
    });
  }

  void save() {
    try {
      final value = ElectricalConsumerDraft(
        pointId: widget.point.id,
        catalogId: presetId,
        kind: kind,
        roomId: room.text.trim().isEmpty ? null : room.text.trim(),
        installedWatts: double.tryParse(watts.text.replaceAll(',', '.')),
        demandFactor: double.tryParse(demand.text.replaceAll(',', '.')),
        isDedicated: dedicated,
        isWetZone: wet,
        isNonSwitchable: critical,
        threePhase: threePhase,
        lockedLineId: line.text.trim().isEmpty ? null : line.text.trim(),
        estimated: estimated,
      );
      value.validate();
      if (value.installedWatts == null || value.demandFactor == null ||
          kind == ElectricalConsumerKind.unknown) {
        throw const FormatException('Укажи тип, мощность и коэффициент.');
      }
      Navigator.of(context).pop(value);
    } on FormatException catch (e) {
      setState(() => error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FractionallySizedBox(
        heightFactor: .88,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, 8, 16,
              MediaQuery.viewInsetsOf(context).bottom + 20),
          children: [
            Row(children:[
              const CircleAvatar(child:Icon(Icons.bolt_outlined)),
              const SizedBox(width:12),
              Expanded(child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(widget.point.label.trim().isEmpty?widget.point.type.label:widget.point.label,
                  maxLines:2,overflow:TextOverflow.ellipsis,style:Theme.of(context).textTheme.titleMedium),
                const Text('Нагрузка точки',style:TextStyle(fontSize:12)),
              ])),
              IconButton(tooltip:'Закрыть без сохранения',onPressed:()=>Navigator.pop(context),icon:const Icon(Icons.close)),
            ]),
            const SizedBox(height:12),
            AnimatedBuilder(animation:Listenable.merge([watts,demand]),builder:(_,child){
              final w=double.tryParse(watts.text.replaceAll(',','.'));
              final k=double.tryParse(demand.text.replaceAll(',','.'));
              final valid=w!=null && k!=null && w.isFinite && w>=0 && k>=0 && k<=1 && (w*k).isFinite;
              final text=valid?'${(w*k).toStringAsFixed(1).replaceAll(".",",")} Вт':'—';
              return Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(
                color:Theme.of(context).colorScheme.surfaceContainerHigh,borderRadius:BorderRadius.circular(16)),
                child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(estimated?'Расчётная мощность · оценка':'Расчётная мощность'),
                  AnimatedSwitcher(duration:const Duration(milliseconds:170),child:Text(text,key:ValueKey(text),
                    style:Theme.of(context).textTheme.headlineSmall)),
                  const Text('Мощность прибора × коэффициент спроса',style:TextStyle(fontSize:12)),
                ]));
            }),
            const SizedBox(height:8),
            const Text('Значения из справочника оценочные. Введи паспортную мощность для уточнения.',style:TextStyle(fontSize:12)),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const ValueKey('electrical-device-preset'),
              initialValue: presetId,
              isExpanded: true,
              decoration:InputDecoration(labelText:'Тип прибора',hintText:switch(kind){
                ElectricalConsumerKind.lighting=>'Освещение',ElectricalConsumerKind.sockets=>'Розетки',
                _=>'Выбери тип',
              }),
              items: [for (final p in ElectricalDeviceCatalog.presets)
                DropdownMenuItem(value: p.id,
                    child: Text(p.title, overflow: TextOverflow.ellipsis))],
              onChanged: choosePreset,
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('electrical-consumer-room'),
              controller: room,
              decoration: const InputDecoration(
                  labelText: 'Помещение', hintText: 'Автоматически по плану'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('electrical-consumer-watts'),
              controller: watts,
              onChanged: (_) => setState(()=>estimated = false),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'Установленная мощность', suffixText: 'Вт'),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('electrical-consumer-demand'),
              controller: demand,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                  labelText: 'K спроса', helperText: 'От 0 до 1'),
            ),
            SwitchListTile(
              title: const Text('Отдельная линия'),
              value: dedicated,
              onChanged: (v) => setState(() => dedicated = v)),
            SwitchListTile(
              title: const Text('Мокрая зона'),
              value: wet,
              onChanged: (v) => setState(() => wet = v)),
            SwitchListTile(
              title: const Text('Неотключаемая линия'),
              value: critical,
              onChanged: (v) => setState(() => critical = v)),
            SwitchListTile(
              title: const Text('Трёхфазный потребитель'),
              value: threePhase,
              onChanged: (v) => setState(() => threePhase = v)),
            const SizedBox(height: 8),
            TextField(
              key: const ValueKey('electrical-consumer-line-lock'),
              controller: line,
              decoration: const InputDecoration(
                labelText: 'Ручная линия (не трогать при пересчёте)',
                helperText: 'Оставь пустым для автоматической группировки'),
            ),
            if (error != null) Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Text(error!, style: TextStyle(
                  color: Theme.of(context).colorScheme.error)),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('electrical-consumer-save'),
              onPressed: save,
              child: const Text('Сохранить нагрузку')),
          ],
        ),
      ),
    );
  }
}

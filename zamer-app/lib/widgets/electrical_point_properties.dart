import 'package:flutter/material.dart';
import 'electrical_interactive.dart';
import '../models/models.dart';
import '../services/electrical_frame_geometry.dart';
import '../services/electrical_device_catalog.dart';
import '../services/electrical_mechanism_edit.dart';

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
  bool get useMechanisms => widget.floor != null || draft.mechanismRecords.isNotEmpty;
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
    if(canFrame && useMechanisms){
      try{ElectricalMechanismEdit.initialize(draft);} on FormatException catch(e){error=e.message;}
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
    if(canFrame && useMechanisms){
      final issue=ElectricalMechanismEdit.problem(draft);
      if(issue!=null){setState(()=>error=issue);return;}
      if(draft.modules.length==1 && draft.mechanismRecords.isNotEmpty){
        final r=draft.mechanismRecords.single;
        draft.deviceCatalogId=r.catalogId;
      }else if(draft.modules.length>1){
        draft.deviceCatalogId=null;
      }
    }
    final variant = ElectricalDeviceCatalog.byId(draft.deviceCatalogId);
    if (variant != null && !variant.matches(draft)) {
      draft.deviceCatalogId = null;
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

  String _mm(double n) {
    final s = n.toStringAsFixed(3);
    return s.replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
  }

  Future<void> _pickVariant() async {
    final variants = ElectricalDeviceCatalog.forType(widget.point.type);
    final choice = await showModalBottomSheet<String>(
      context: context, showDragHandle: true, isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .68),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.only(bottom: 12),
            children: [
              const ListTile(title: Text('Тип механизма / оборудования'),
                subtitle: Text('Тип для проекта, не схема подключения')),
              ListTile(
                key: const ValueKey('electrical-variant-unspecified'),
                title: const Text('Не указан'),
                trailing: draft.deviceCatalogId == null ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(sheet, '')),
              for (final v in variants)
                ListTile(
                  key: ValueKey('electrical-variant-${v.id}'),
                  title: Text(v.title),
                  trailing: draft.deviceCatalogId == v.id ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(sheet, v.id)),
            ],
          ),
        ),
      ),
    );
    if (!mounted || choice == null) return;
    setState(() {
      draft.deviceCatalogId = choice.isEmpty ? null : choice;
      final v = ElectricalDeviceCatalog.byId(draft.deviceCatalogId);
      if (v?.module != null && draft.modules.length == 1) {
        if(useMechanisms){ElectricalMechanismEdit.replace(draft,0,v!.module!);}
        else{draft.modules[0] = v!.module!;}
      }
      if(canFrame && useMechanisms && draft.modules.length==1 &&
          ElectricalMechanismEdit.problem(draft)==null){
        final old=draft.mechanismRecords.single;
        ElectricalMechanismEdit.update(draft,0,catalogId:draft.deviceCatalogId,label:old.label,group:old.group);
      }
      error = null;
    });
  }

  Future<void> _editMechanism(int index) async {
    final old=draft.mechanismRecords[index];
    final labelCtrl=TextEditingController(text:old.label);
    final groupCtrl=TextEditingController(text:old.group);
    String? variant=old.catalogId;
    final available=ElectricalDeviceCatalog.variants.where((v)=>v.module==old.module).toList();
    bool? accepted;
    final route=DialogRoute<bool>(context:context,builder:(dialog)=>StatefulBuilder(
      builder:(context,update)=>AlertDialog(
        title:Text('Механизм ${index+1} · ${old.id}'),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,children:[
          Text(old.module.label),
          TextField(controller:labelCtrl,key:const ValueKey('mechanism-label'),decoration:const InputDecoration(labelText:'Назначение',hintText:'Например, свет кухни')),
          TextField(controller:groupCtrl,key:const ValueKey('mechanism-group'),decoration:const InputDecoration(labelText:'Метка группы',helperText:'Не создаёт электрическое соединение')),
          DropdownButtonFormField<String>(key:const ValueKey('mechanism-catalog'),
            initialValue:variant??'',isExpanded:true,decoration:const InputDecoration(labelText:'Разновидность'),
            items:[
              const DropdownMenuItem(value:'',child:Text('Не указана')),
              if(variant!=null&&!available.any((v)=>v.id==variant))
                DropdownMenuItem(value:variant!,child:const Text('Сохранённый тип')),
              for(final v in available)DropdownMenuItem(value:v.id,child:Text(v.title,overflow:TextOverflow.ellipsis)),
            ],
            onChanged:(v)=>update(()=>variant=v==null||v.isEmpty?null:v)),
          const SizedBox(height:8),
          const Text('Тип, назначение и метка сохраняются отдельно от рамки.'),
        ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(dialog,false),child:const Text('Отмена')),
          FilledButton(key:const ValueKey('mechanism-save'),onPressed:()=>Navigator.pop(dialog,true),child:const Text('Готово')),
        ],
      )));
    try{accepted=await Navigator.of(context).push(route);await route.completed;
      if(mounted&&accepted==true){
        setState((){
          ElectricalMechanismEdit.update(draft,index,catalogId:variant,label:labelCtrl.text,group:groupCtrl.text);
          if(draft.modules.length==1)draft.deviceCatalogId=variant;
          error=null;
        });
      }
    } finally {labelCtrl.dispose();groupCtrl.dispose();}
  }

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
        height: MediaQuery.sizeOf(context).height * .84,
        child: SafeArea(
          child: Column(
            children: [
              SoftEntry(child:Container(
                margin:const EdgeInsets.fromLTRB(12,10,12,8),padding:const EdgeInsets.symmetric(vertical:6),
                decoration:BoxDecoration(borderRadius:BorderRadius.circular(20),
                  gradient:LinearGradient(colors:[Theme.of(context).colorScheme.primary.withValues(alpha:.16),
                    Theme.of(context).colorScheme.surfaceContainerHigh])),
                child:Material(type:MaterialType.transparency,child:ListTile(
                  leading:CircleAvatar(child:Icon(switch(draft.type){
                    ElectricalPointType.ceilingLight||ElectricalPointType.wallLight=>Icons.lightbulb_outline,
                    ElectricalPointType.switchPoint=>Icons.toggle_on_outlined,
                    ElectricalPointType.junctionBox=>Icons.hub_outlined,
                    ElectricalPointType.panel=>Icons.view_week_outlined,
                    _=>Icons.power_outlined,
                  })),
                  title:const Text('Свойства точки',style:TextStyle(fontSize:16,fontWeight:FontWeight.w700)),
                  subtitle:Text(widget.point.type.label),
                trailing: IconButton(
                  tooltip: 'Закрыть без сохранения',
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.pop(context),
                ),
              )))),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  children: [
                    AnimatedBuilder(animation:Listenable.merge([power,height,circuit,label]),builder:(_,child)=>
                      Padding(padding:const EdgeInsets.only(top:4,bottom:14),child:Column(
                        crossAxisAlignment:CrossAxisAlignment.start,children:[
                          Text(label.text.trim().isEmpty?widget.point.type.label:label.text,
                            style:Theme.of(context).textTheme.titleLarge,maxLines:1,overflow:TextOverflow.ellipsis),
                          Text([if(circuit.text.trim().isNotEmpty)circuit.text.trim(),
                            if(height.text.isNotEmpty)'${height.text.replaceFirst(RegExp(r"\.0$"),"")} мм',
                            if((double.tryParse(power.text.replaceAll(',','.'))??0)>0)'${power.text} Вт',
                            if(draft.modules.length>1)'Мест · ${draft.modules.length}',
                          ].join('   ·   '),style:Theme.of(context).textTheme.bodySmall),
                        ]))),
                    TextField(
                      key: const ValueKey('point-label'),
                      controller: label,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        filled:true,prefixIcon:Icon(Icons.edit_outlined),border:OutlineInputBorder(borderRadius:BorderRadius.all(Radius.circular(14))),
                        labelText: 'Подпись',
                        hintText: 'Например: у рабочего стола',
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      key: const ValueKey('point-circuit'),
                      controller: circuit,
                      decoration: InputDecoration(
                        filled:true,prefixIcon:const Icon(Icons.account_tree_outlined),
                        border:OutlineInputBorder(borderRadius:BorderRadius.circular(14)),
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
                    if(groups.isNotEmpty) SizedBox(height:48,child:ListView(
                      scrollDirection:Axis.horizontal,children:[for(final g in groups)
                        Padding(padding:const EdgeInsets.only(right:6),child:ChoiceChip(label:Text(g),
                          selected:g==circuit.text,onSelected:(on)=>setState(()=>circuit.text=on?g:''))),
                      ])),
                    const SizedBox(height:12),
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
                    if (widget.floor != null && draft.modules.length <= 1 &&
                        ElectricalDeviceCatalog.forType(widget.point.type).isNotEmpty)
                      ListTile(
                        key: const ValueKey('electrical-variant-picker'),
                        tileColor:Theme.of(context).colorScheme.surfaceContainerHigh,
                        shape:RoundedRectangleBorder(borderRadius:BorderRadius.circular(15)),
                        leading:const Icon(Icons.tune),contentPadding:const EdgeInsets.symmetric(horizontal:10),
                        title: const Text('Тип механизма / оборудования'),
                        subtitle: Text(ElectricalDeviceCatalog.title(draft) ??
                          (draft.deviceCatalogId == null ? 'Не указан' : 'Уточни тип')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: _pickVariant,
                      ),
                    if (widget.floor == null || widget.point.type != ElectricalPointType.switchPoint)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      leading:const Icon(Icons.bolt_outlined),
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
                        leading:const Icon(Icons.view_column_outlined),
                        title: const Text('Состав рамки'),
                        initiallyExpanded: widget.floor != null && draft.modules.length > 1,
                        subtitle: Text(draft.modules.length == 1 ? '1 механизм · дополнительные настройки' : '${draft.modules.length} мест'),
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
                                if(useMechanisms){
                                  try{ElectricalMechanismEdit.resize(draft,n);error=null;} on FormatException catch(e){error=e.message;}
                                  return;
                                }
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
                              key: ValueKey('point-module-row-$i-${draft.modules[i].name}'),
                              padding: const EdgeInsets.only(top: 12),
                              child:Column(crossAxisAlignment:CrossAxisAlignment.stretch,children:[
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
                                      if (v != null) setState(() {
                                        if(useMechanisms){try{ElectricalMechanismEdit.replace(draft,i,v);error=null;}on FormatException catch(e){error=e.message;}}
                                        else{draft.modules[i]=v;}
                                      });
                                    },
                                  ),
                                  if(useMechanisms && ElectricalMechanismEdit.problem(draft)==null &&
                                      draft.mechanismRecords.length==draft.modules.length)
                                    Row(children:[
                                      Expanded(child:TextButton.icon(
                                        key:ValueKey('mechanism-edit-$i'),
                                        onPressed:()=>_editMechanism(i),icon:const Icon(Icons.tune,size:16),
                                        label:Text(draft.mechanismRecords[i].label.isEmpty
                                          ?'Параметры · ${draft.mechanismRecords[i].id}'
                                          :draft.mechanismRecords[i].label,maxLines:1,overflow:TextOverflow.ellipsis))),
                                      IconButton(tooltip:'Переместить раньше',key:ValueKey('mechanism-up-$i'),
                                        onPressed:i==0?null:()=>setState(()=>ElectricalMechanismEdit.move(draft,i,i-1)),
                                        icon:const Icon(Icons.keyboard_arrow_up)),
                                      IconButton(tooltip:'Переместить позже',key:ValueKey('mechanism-down-$i'),
                                        onPressed:i==draft.modules.length-1?null:()=>setState(()=>ElectricalMechanismEdit.move(draft,i,i+1)),
                                        icon:const Icon(Icons.keyboard_arrow_down)),
                                    ]),
                              ]),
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
                padding: const EdgeInsets.fromLTRB(18,8,18,12),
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

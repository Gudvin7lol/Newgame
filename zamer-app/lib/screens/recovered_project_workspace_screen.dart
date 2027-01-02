import '../widgets/workspace_back.dart';
import '../design_system/zamer_press_effect.dart';
import 'dart:async';
import '../widgets/element_attachments.dart';
import 'dart:convert';
import '../services/floor_history.dart';
import '../services/survey_geometry.dart';

import 'package:flutter/material.dart';

import '../application/workspace_session.dart';

import '../design_system/zamer_components.dart';
import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import '../services/workspace_resume.dart';
import '../services/geometry_service.dart';
import '../services/report_service.dart';
import '../widgets/recovered_workspace_navigation.dart';
import '../widgets/workspace_master_header.dart';
import '../widgets/workspace_mode_context.dart';
import 'finance_screen.dart';
import 'estimate_screen.dart';
import 'floor_3d_screen.dart';
import 'electrical_screen.dart';
import 'procurement_screen.dart';
import 'layered_elevations_screen.dart';
import 'master_profile_screen.dart';
import 'measurement_review_screen.dart';
import 'native_project_screen.dart';
import 'plan_geometry_tools_screen.dart';
import 'recovered_measure_workspace_screen.dart';
import 'scan_plan_screen.dart';

/// Unified recovery shell after the +108 branch split.
///
/// It deliberately composes the newest functional screens instead of
/// restoring an old FloorWorkspace implementation.
class RecoveredProjectWorkspaceScreen extends StatefulWidget {
  const RecoveredProjectWorkspaceScreen({
    super.key,
    required this.project,
    required this.floor,
    required this.onChanged,
    this.initialMode = 0, this.initialEngineering = false,
    this.initialElectricalView,
    this.resume,
  });

  final MeasureProject project;
  final FloorPlan floor;
  final Future<void> Function() onChanged;

  /// 0 = Measure, 1 = 3D, 2 = Elevations.
  final int initialMode;
  final bool initialEngineering;
  final ElectricalWorkspaceView? initialElectricalView;
  final WorkspaceResume? resume;

  @override
  State<RecoveredProjectWorkspaceScreen> createState() =>
      _RecoveredProjectWorkspaceScreenState();
}

class _RecoveredProjectWorkspaceScreenState
    extends State<RecoveredProjectWorkspaceScreen> {
  late final MeasureBookmark _measureBookmark;
  int _revision = 0;
  bool _saveFailed = false;
  Future<void>? _pendingWrite;
  bool _leaving=false;
  int _mode = 0;
  bool _wallFocus = false;
  final _history=FloorHistory();
  int get _historyIndex=>_history.index;
  int _lastWalls=0;
  bool _hasLocks=false;
  void _trackFloor(){
    _lastWalls=widget.floor.walls.length;
    _hasLocks=widget.floor.walls.any((w)=>w.lockLength||w.lockDirection);
  }

  @override
  void initState() {
    super.initState();
    final resume = widget.resume;
    final id = widget.floor.id;
    _measureBookmark = MeasureBookmark(
      onViewport:(view)=>unawaited(resume?.saveView(id,view)),
      domain: widget.initialEngineering ? WorkspaceDomain.engineering : widget.initialElectricalView != null ? WorkspaceDomain.electrical :
          resume?.domain(id) ?? WorkspaceDomain.plan,
      electricalView: widget.initialElectricalView ?? ElectricalWorkspaceView.pointsRoutes,
      onDomain: (domain) => unawaited(resume?.remember(id, domain)),
    );
    _measureBookmark.viewport=resume?.viewport(id);
    unawaited(resume?.remember(id, _measureBookmark.domain));
    _mode = widget.initialMode.clamp(0, 2).toInt();
    _history.record(jsonEncode(widget.floor.toJson()));
    _trackFloor();
  }

  DateTime _lastCheckpoint=DateTime.now();
  void _recordHistory() {
    final snapshot = jsonEncode(widget.floor.toJson());
    if(snapshot!=_history.current&&DateTime.now().difference(_lastCheckpoint).inMinutes>=10){
      FloorHistory.checkpoint(widget.project,widget.floor,_history.current,'Перед правкой',automatic:true);
      _lastCheckpoint=DateTime.now();
    }else if((_lastWalls-widget.floor.walls.length).abs()>=2){
      FloorHistory.checkpoint(widget.project,widget.floor,_history.current,'До изменения стен',automatic:true);
    }
    _trackFloor();
    _history.record(snapshot);
  }

  Future<void> _persist() {
    final write=_write();
    _pendingWrite=write;
    if(mounted)setState((){});
    return write.whenComplete((){
      if(identical(_pendingWrite,write)){
        _pendingWrite=null;
        if(mounted)setState((){});
      }
    });
  }

  Future<void> _write() async {
    final revision = ++_revision;
    var failed = false;
    try {
      await widget.onChanged();
    } catch (_) {
      failed = true;
    }
    if (!mounted || revision != _revision) return;
    final wasFailed = _saveFailed;
    setState(() => _saveFailed = failed);
    if (failed && ModalRoute.of(context)?.isCurrent != true) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: const Text('Не сохранено. Изменения остались в памяти.'),
          action: SnackBarAction(label: 'Повторить', onPressed: _persist),
        ));
    } else if (wasFailed) {
      ScaffoldMessenger.of(context).removeCurrentSnackBar(
        reason: SnackBarClosedReason.remove,
      );
    }
  }

  Future<void> _changed({bool restoring=false}) async {
    if(!restoring&&_hasLocks){
      final before=FloorPlan.fromJson(jsonDecode(_history.current) as Map<String,dynamic>);
      final error=SurveyGeometry.lockConflict(before,widget.floor);
      if(error!=null){
        setState(()=>widget.floor.restoreFrom(before));
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(error)));
        return;
      }
    }
    GeometryService.syncRoomMetadata(widget.floor);
    _recordHistory();
    await _persist();
  }

  Future<void> _travel(int delta) async {
    final data=_history.travel(delta);
    if(data==null)return;
    widget.floor.restoreFrom(FloorPlan.fromJson(jsonDecode(data) as Map<String,dynamic>));
    _trackFloor();
    await _persist();
  }

  Future<void> _versions()async{
    final floor=widget.floor;
    await showModalBottomSheet<void>(context:context,showDragHandle:true,isScrollControlled:true,useSafeArea:true,
      backgroundColor:ZamerColors.surface,builder:(ctx)=>SafeArea(child:SizedBox(height:MediaQuery.sizeOf(ctx).height*.65,
        child:ListView(children:[
          ListTile(title:const Text('Версии этажа'),subtitle:Text('${floor.name} · остальные этажи и цены сохранятся')),
          ListTile(leading:const Icon(Icons.bookmark_add_outlined),title:const Text('Сохранить версию'),onTap:()async{
            var input='';
            final name=await showDialog<String>(context:ctx,builder:(c)=>AlertDialog(title:const Text('Новая версия'),
              content:TextField(maxLength:60,onChanged:(v)=>input=v,decoration:const InputDecoration(hintText:'Название версии')),
              actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),
                FilledButton(onPressed:()=>Navigator.pop(c,input.trim()),child:const Text('Сохранить'))]));
            if(name==null||!ctx.mounted)return;
            FloorHistory.checkpoint(widget.project,floor,jsonEncode(floor.toJson()),name.isEmpty?'Ручная версия':name);
            Navigator.pop(ctx);await _persist();
          }),
          for(final version in widget.project.revisions)
            for(final old in version.floors.where((v)=>v.id==floor.id))
              ListTile(leading:const Icon(Icons.history),title:Text(version.label),
                subtitle:Text('${version.createdAt.toLocal().toString().substring(0,16)} · ${old.walls.length} стен · CAD ${old.drafts.length}'),
                onTap:()async{
                  final ok=await showDialog<bool>(context:ctx,builder:(c)=>AlertDialog(title:Text(version.label),
                    content:const Text('Восстановить этот этаж? Текущее состояние сохранится в автоверсии.'),
                    actions:[TextButton(onPressed:()=>Navigator.pop(c),child:const Text('Отмена')),
                      FilledButton(onPressed:()=>Navigator.pop(c,true),child:const Text('Восстановить'))]));
                  if(ok!=true||!ctx.mounted)return;
                  FloorHistory.checkpoint(widget.project,floor,jsonEncode(floor.toJson()),'До восстановления',automatic:true);
                  floor.restoreFrom(FloorPlan.fromJson(old.toJson()));
                  _lastWalls=floor.walls.length;
                  Navigator.pop(ctx);await _changed(restoring:true);
                }),
        ]))));
  }

  void _selectPrimaryMode(int mode) {
    final next = mode.clamp(0, 2).toInt();
    if (next == _mode) return;
    setState(() { _wallFocus = false; _mode = next; });
  }

  Future<void> _goHome() async {
    if(_leaving)return;
    _leaving=true;
    try{
      while(_pendingWrite!=null){
        await _pendingWrite;
        if(!mounted)return;
      }
      if(mounted)await _confirmExit();
    } finally {_leaving=false;}
  }

  Future<void> _confirmExit() async {
    if (_saveFailed) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Выйти без сохранения?'),
          content: const Text('Последние правки есть только в памяти. '
              'При закрытии приложения они могут пропасть. '
              'В профиле можно сделать резервную копию.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Выйти без сохранения'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Остаться'),
            ),
          ],
        ),
      );
      if (!mounted || leave != true) return;
    }
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  void _openMeasurementReview() {
    Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => MeasurementReviewScreen(floor: widget.floor),
      ),
    );
  }

  Future<void> _openGeometryTools({
    PlanGeometryTool initialTool = PlanGeometryTool.radius,
  }) async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => PlanGeometryToolsScreen(
          floor: widget.floor,
          onChanged: _changed,
          initialTool: initialTool,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _scanOrImport() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ScanPlanScreen(
          floor: widget.floor,
          onChanged: _changed,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openProfile() async {
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (profileContext) => MasterProfileScreen(
          project: widget.project,
          projectCount: 1,
          onBack: () => Navigator.pop(profileContext),
          onHome: () {
            Navigator.pop(profileContext);
            _goHome();
          },
          onOpenMeasure: () {
            Navigator.pop(profileContext);
            _selectPrimaryMode(0);
          },
          onOpen3D: () {
            Navigator.pop(profileContext);
            _selectPrimaryMode(1);
          },
          onOpenElevations: () {
            Navigator.pop(profileContext);
            _selectPrimaryMode(2);
          },
        ),
      ),
    );
  }

  Future<void> _switchFloor(FloorPlan floor) async {
    if (floor.id == widget.floor.id || !mounted) return;
    if (_saveFailed) {
      await _persist();
      if (!mounted || _saveFailed) return;
    }
    await Navigator.pushReplacement<void, void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => RecoveredProjectWorkspaceScreen(
          project: widget.project,
          floor: floor,
          onChanged: widget.onChanged,
          resume: widget.resume,
          initialMode: _mode,
        ),
      ),
    );
  }

  Future<void> _addFloor() async {
    final nextNumber = widget.project.floors.length + 1;
    final floor = FloorPlan(
      id: 'f-${DateTime.now().microsecondsSinceEpoch}',
      name: 'Этаж $nextNumber',
    );
    widget.project.floors.add(floor);
    await _persist();
    if (mounted && !_saveFailed) await _switchFloor(floor);
  }

  Future<void> _showFloorPicker() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: ZamerColors.surface,
      barrierColor: Colors.black.withValues(alpha: .70),
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Этажи', style: ZamerTypography.h3),
              const SizedBox(height: 8),
              for (final floor in widget.project.floors)
                ZActionTile(
                  icon: floor.id == widget.floor.id
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_unchecked_rounded,
                  title: floor.name,
                  subtitle: floor.id == widget.floor.id
                      ? 'Текущий этаж'
                      : '${floor.walls.length} стен',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _switchFloor(floor);
                  },
                ),
              const SizedBox(height: 4),
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  _addFloor();
                },
                icon: const Icon(Icons.add_rounded),
                label: const Text('Добавить этаж'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openProjectLedger(Widget page) async {
    // All three pages edit the project, not the current floor. Use the same
    // persistence callback without adding entries to the floor undo stack.
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => page),
    );
    if (mounted) setState(() {});
  }

  Future<void> _drawingSet()async{
    bool large=false;int scale=50;
    final ok=await showModalBottomSheet<bool>(context:context,showDragHandle:true,builder:(ctx)=>StatefulBuilder(
      builder:(ctx,refresh)=>SafeArea(child:Padding(padding:const EdgeInsets.all(16),child:Column(mainAxisSize:MainAxisSize.min,children:[
        Text('Комплект чертежей',style:Theme.of(ctx).textTheme.titleLarge),
        const Text('Планы в масштабе, ведомость проёмов и схемы стен. Печатайте в масштабе 100 %.'),
        Wrap(spacing:8,children:[for(final v in [false,true])ChoiceChip(label:Text(v?'А3':'А4'),selected:large==v,onSelected:(_)=>refresh(()=>large=v))]),
        Wrap(spacing:8,children:[for(final v in [20,50,100])ChoiceChip(label:Text('1:$v'),selected:scale==v,onSelected:(_)=>refresh(()=>scale=v))]),
        FilledButton.icon(onPressed:()=>Navigator.pop(ctx,true),icon:const Icon(Icons.picture_as_pdf),label:const Text('Поделиться PDF')),
      ])))));
    if(ok!=true||!mounted)return;
    try{await ReportService.shareDrawingSet(widget.project,widget.floor,large,scale);}
    catch(e){if(mounted)ScaffoldMessenger.of(context).showSnackBar(SnackBar(content:Text(e is StateError?e.message:'Не удалось собрать PDF')));}
  }

  Future<void> _showProjectActions() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: ZamerColors.surface,
      barrierColor: Colors.black.withValues(alpha: .70),
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => ZSheetFrame(
        title: 'Действия проекта',
        description: '${widget.project.name} • ${widget.floor.name}',
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(leading:const Icon(Icons.collections_bookmark_outlined),title:const Text('Журнал объекта'),
              onTap:(){Navigator.pop(sheetContext);Navigator.push(context,MaterialPageRoute(builder:(_)=>SiteJournal(widget.project,()=>_changed())));}),
            ListTile(leading:const Icon(Icons.history),title:const Text('Версии этажа'),
              onTap:(){Navigator.pop(sheetContext);_versions();}),
            ListTile(leading:const Icon(Icons.print_outlined),title:const Text('Комплект чертежей'),
              onTap:(){Navigator.pop(sheetContext);_drawingSet();}),
            Row(
              children: [
                for (final (label, icon, page) in [
                  ('Смета', Icons.calculate_outlined, EstimateScreen(
                    project: widget.project, onChanged: _persist,
                  )),
                  ('Закупки', Icons.inventory_2_outlined, ProcurementScreen(
                    project: widget.project, onChanged: _persist,
                  )),
                  ('Финансы', Icons.account_balance_wallet_outlined, FinanceScreen(
                    project: widget.project, onChanged: _persist,
                  )),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 12,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(ZamerRadius.md),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(sheetContext);
                          _openProjectLedger(page);
                        },
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: 22),
                            const SizedBox(height: 5),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(label),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            ZActionTile(
              icon: Icons.layers_outlined,
              title: 'Этажи',
              subtitle: 'Переключить или добавить этаж внутри проекта',
              onTap: () {
                Navigator.pop(sheetContext);
                _showFloorPicker();
              },
            ),
            ZActionTile(
              icon: Icons.fact_check_outlined,
              title: 'Проверка обмера',
              subtitle: 'Контур, размеры, диагонали и источники',
              onTap: () {
                Navigator.pop(sheetContext);
                _openMeasurementReview();
              },
            ),
            ZActionTile(
              icon: Icons.architecture_outlined,
              title: 'Радиусы и узлы',
              subtitle: 'Точная геометрия стен',
              onTap: () {
                Navigator.pop(sheetContext);
                _openGeometryTools();
              },
            ),
            ZActionTile(
              icon: Icons.document_scanner_outlined,
              title: 'Скан / импорт плана',
              subtitle: 'Фото, план и калибровка масштаба',
              onTap: () {
                Navigator.pop(sheetContext);
                _scanOrImport();
              },
            ),
            ZActionTile(
              icon: Icons.picture_as_pdf_outlined,
              title: 'PDF-отчёт',
              subtitle: 'Документация текущего этажа',
              onTap: () {
                Navigator.pop(sheetContext);
                ReportService.shareFloorPdf(widget.project, widget.floor);
              },
            ),
            ZActionTile(
              icon: Icons.person_outline_rounded,
              title: 'Профиль',
              onTap: () {
                Navigator.pop(sheetContext);
                _openProfile();
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _secondaryMode({
    required String label,
    required String title,
    required String subtitle,
    required IconData icon,
    required Widget child,
  }) {
    final roomCount = GeometryService.roomFaces(widget.floor).length;
    return Scaffold(
      backgroundColor: ZamerColors.background,
      appBar: _mode == 2 ? null : ZWorkspaceHeader(
        projectName: widget.project.name,
        floorName: widget.floor.name,
        modeLabel: label,
        onCheck: _openMeasurementReview,
        onUndo: _historyIndex > 0 ? () => _travel(-1) : null,
        onRedo: _historyIndex < _history.length - 1 ? () => _travel(1) : null,
        canUndo: _historyIndex > 0,
        canRedo: _historyIndex < _history.length - 1,
        onMore: _showProjectActions,
      ),
      body: Column(
        children: [
          // On phones the header already names the active view. Reserve the
          // extra metrics row for a display wide enough to show it in full.
          if (MediaQuery.sizeOf(context).shortestSide >= 600 && _mode != 2)
            ZWorkspaceContextStrip(
            icon: icon,
            title: title,
            subtitle: subtitle,
            metrics: [
              ZWorkspaceMetric(
                icon: Icons.square_foot_outlined,
                value: '${widget.floor.walls.length}',
                label: 'стен',
              ),
              ZWorkspaceMetric(
                icon: Icons.grid_view_outlined,
                value: '$roomCount',
                label: 'пом.',
              ),
              ZWorkspaceMetric(
                icon: Icons.chair_alt_outlined,
                value: '${widget.floor.planObjects.length}',
                label: 'объектов',
              ),
            ],
          ),
          Expanded(child: _mode == 2 ? SafeArea(bottom: false, child: child) : child),
          TweenAnimationBuilder<double>(
            duration: Duration(milliseconds: MediaQuery.disableAnimationsOf(context) ? 0 : 340),
            curve: Curves.easeInOutCubic,
            tween: Tween(end: _mode == 2 && _wallFocus ? 0.0 : 1.0),
            builder: (_,v,child) => ClipRect(child: Align(alignment: Alignment.topCenter,
              heightFactor: v, child: IgnorePointer(ignoring: v < 1, child: Opacity(opacity: v,child:child)))),
            child: ZRecoveredWorkspacePrimaryNav(
            selectedIndex: _mode,
            onSelected: _selectPrimaryMode,
            onHome: _goHome,
            onProfile: _openProfile,
          )),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return WorkspaceBack(onExit:_saveFailed || _pendingWrite!=null ? _goHome:null,
      child:BackStep(BackLevel.mode,action:_mode==0?null:()=>_selectPrimaryMode(0),
      child: Column(
        children: [
          if (_saveFailed)
            Material(
              color: Theme.of(context).colorScheme.errorContainer,
              child: SafeArea(
                bottom: false,
                child: Row(children: [
                  const SizedBox(width: 12),
                  const Expanded(child: Text('Изменения не сохранены')),
                  TextButton(onPressed: _persist, child: const Text('Повторить')),
                ]),
              ),
            ),
          Expanded(child: WorkspaceMotion(index: _mode, child: _workspace())),
        ],
      )),
    );
  }

  Widget _workspace() {
    if (_mode == 0) {
      return RecoveredMeasureWorkspaceScreen(
        bookmark: _measureBookmark,
        project: widget.project,
        floor: widget.floor,
        onChanged: _changed,
        onUndo: _historyIndex > 0 ? () => _travel(-1) : null,
        onRedo: _historyIndex < _history.length - 1 ? () => _travel(1) : null,
        canUndo: _historyIndex > 0,
        canRedo: _historyIndex < _history.length - 1,
        onMore: _showProjectActions,
        onOpen3D: () => _selectPrimaryMode(1),
        onOpenReview: _openMeasurementReview,
        onOpenGeometry: _openGeometryTools,
        onOpenFloors: _showFloorPicker,
        onHome: _goHome,
        onProfile: _openProfile,
        onPrimaryMode: _selectPrimaryMode,
      );
    }

    if (_mode == 1) {
      return _secondaryMode(
        label: '3D',
        title: 'Пространственная модель',
        subtitle: 'Realtime-сцена, прогулка и фоторендер',
        icon: Icons.view_in_ar_outlined,
        child: const bool.fromEnvironment('ZAMER_NATIVE_PROJECT')
          ? NativeProjectScreen(floor:widget.floor,
              orbitCenter:_measureBookmark.viewport==null?null:Offset(
                _measureBookmark.viewport!.centerXMm,_measureBookmark.viewport!.centerYMm),
              onOpen2D:()=>_selectPrimaryMode(0), onClosed:()=>_selectPrimaryMode(0))
          : Floor3DScreen(
          floor: widget.floor, embedded: true,
          onNativeClosed: () => _selectPrimaryMode(0),
          initialPlanViewport: _measureBookmark.viewport,
          onPlanViewportChanged: (value) => _measureBookmark.viewport = value,
        ),
      );
    }

    return _secondaryMode(
      label: 'РАЗВЁРТКИ',
      title: 'Развёртки и рабочая документация',
      subtitle: 'Стены, проёмы, электрика, инженерия, объекты и отделка',
      icon: Icons.view_carousel_outlined,
      child: LayeredElevationsScreen(
        onFocusChanged: (value) => setState(() => _wallFocus = value),
        onMore: _showProjectActions, onCheck: _openMeasurementReview,
        onUndo: _historyIndex > 0 ? () => _travel(-1) : null,
        onRedo: _historyIndex < _history.length - 1 ? () => _travel(1) : null,
        project: widget.project,
        floor: widget.floor,
        onChanged: _changed,
      ),
    );
  }
}

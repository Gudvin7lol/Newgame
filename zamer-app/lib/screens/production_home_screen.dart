import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../design_system/home_concept_assets.dart';
import '../design_system/zamer_components.dart';
import '../design_system/zamer_press_effect.dart';
import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import '../services/workspace_resume.dart';
import '../services/home_repair_summary.dart';
import '../services/demo_project_factory.dart';
import '../services/apt150.dart';
import '../services/geometry_service.dart';
import '../services/project_backup_service.dart';
import '../services/project_store.dart';
import '../services/report_service.dart';
import 'recovered_project_workspace_screen.dart';
import 'works_screen.dart';
import 'finance_screen.dart';
import 'electrical_screen.dart';
import 'master_profile_screen.dart';
import 'projects_screen.dart';
import 'scan_plan_screen.dart';

const _bg = ZamerColors.background;
const _surface = ZamerColors.surface;
const _outline = ZamerColors.outline;
const _muted = ZamerColors.textMuted;
const _lastOpenedProjectKey = 'zamer.last_opened_project_id';
const _rememberLastProjectKey = 'zamer.home.remember_last_project';
const _showDemoProjectKey = 'zamer.home.show_demo_project';

enum _ProjectFilter { all, work, demo, planning, active, paused, completed }

/// Production Home aligned with the field workflow.
///
/// A project opens directly into Measure. Floors are managed inside Measure,
/// while Equipment is a Measure layer rather than a top-level destination.
class ProductionHomeScreen extends StatefulWidget {
  const ProductionHomeScreen({super.key});

  @override
  State<ProductionHomeScreen> createState() => _ProductionHomeScreenState();
}

class _ProductionHomeScreenState extends State<ProductionHomeScreen> {
  final ProjectStore _store = ProjectStore();
  final TextEditingController _search = TextEditingController();
  final List<MeasureProject> _projects = <MeasureProject>[];

  bool _loading = true;
  bool _unreadable = false;
  bool _rememberLastProject = true;
  bool _showDemoProject = true;
  String? _lastOpenedProjectId;
  _ProjectFilter _filter = _ProjectFilter.all;

  String _id(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}';

  @override
  void initState() {
    super.initState();
    _search.addListener(_refresh);
    _load();
  }

  @override
  void dispose() {
    _search
      ..removeListener(_refresh)
      ..dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    if (_failure != null) {
      await _saveFromPage();
      if (_failure != null || !mounted) return;
    }
    final preferences = await SharedPreferences.getInstance();
    final result = await _store.loadWithStatus();
    final loaded = <MeasureProject>[...result.projects];
    final remember = preferences.getBool(_rememberLastProjectKey) ?? true;
    final showDemo = preferences.getBool(_showDemoProjectKey) ?? true;

    // Seed a normal project only into a brand-new store. A saved empty
    // list means the user deleted it and must remain empty.
    if (result.fresh) {
      loaded.add(Apt150.create());
      try {
        await _store.save(loaded);
      } catch (error) {
        if (mounted) _error(error);
      }
    }

    // Keep actual edits to the demo and leave existing backups untouched.
    if (!result.unreadable && showDemo &&
        !loaded.any((p) => p.id == DemoProjectFactory.projectId)) {
      loaded.insert(0, DemoProjectFactory.create());
    }

    if (!mounted) return;
    setState(() {
      _projects
        ..clear()
        ..addAll(loaded);
      _rememberLastProject = remember;
      _showDemoProject = showDemo;
      _lastOpenedProjectId = remember
          ? preferences.getString(_lastOpenedProjectKey)
          : null;
      _unreadable = result.unreadable;
      _loading = false;
    });
    if(result.recovered)WidgetsBinding.instance.addPostFrameCallback((_){
      if(mounted)ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Проекты загружены из резервной копии. Проверьте последние правки.')));
    });
  }

  Future<void> _save() => _store.save(_projects);

  int _saveSerial = 0;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _failure;

  Future<void> _saveFromPage() async {
    final serial = ++_saveSerial;
    try {
      await _save();
      if (!mounted || serial != _saveSerial) return;
      _failure?.close();
      _failure = null;
    } catch (_) {
      if (!mounted || serial != _saveSerial) return;
      final messenger = ScaffoldMessenger.of(context);
      messenger.clearSnackBars();
      final notice = messenger.showSnackBar(SnackBar(
        duration: const Duration(days: 1),
        content: const Text('Не сохранено. Правки остались в памяти.'),
        action: SnackBarAction(label: 'Повторить', onPressed: _saveFromPage),
      ));
      _failure = notice;
      notice.closed.then((_){
        if (identical(_failure, notice)) _failure = null;
      });
    }
  }

  Future<void> _rememberOpened(MeasureProject project) async {
    _lastOpenedProjectId = project.id;
    if (mounted) setState(() {});
    if (!_rememberLastProject) return;
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!await preferences.setString(_lastOpenedProjectKey, project.id)) {
        throw StateError('Настройки не записаны');
      }
    } catch (_) {
      if (mounted) _message('Не удалось запомнить последний открытый проект.');
    }
  }

  Iterable<MeasureProject> get _availableProjects => _projects.where((p) =>
      !p.id.startsWith(DemoProjectFactory.demoPrefix) ||
      (_showDemoProject && p.id == DemoProjectFactory.projectId));

  MeasureProject? get _currentProject {
    final remembered = _rememberLastProject ? _lastOpenedProjectId : null;
    if (remembered != null) {
      for (final project in _availableProjects) {
        if (project.id == remembered) return project;
      }
    }
    final work = _projects
        .where((p) => !p.id.startsWith(DemoProjectFactory.demoPrefix))
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (work.isNotEmpty) return work.first;
    return _availableProjects.firstOrNull;
  }

  List<MeasureProject> get _visibleProjects {
    final query = _search.text.trim().toLowerCase();
    final result = _availableProjects.where((project) {
      final demo = project.id.startsWith(DemoProjectFactory.demoPrefix);
      if (_filter == _ProjectFilter.work && demo) return false;
      if (_filter == _ProjectFilter.demo && !demo) return false;
      if (_filter.index >= _ProjectFilter.planning.index && _filter.name != project.stage.name) return false;
      if (query.isEmpty) return true;
      return project.name.toLowerCase().contains(query) ||
          project.address.toLowerCase().contains(query);
    }).toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return result;
  }

  double _area(MeasureProject project) {
    var total = 0.0;
    for (final floor in project.floors) {
      for (final room in GeometryService.roomFaces(floor)) {
        total += room.areaM2;
      }
    }
    return total;
  }

  int _roomCount(MeasureProject project) {
    var total = 0;
    for (final floor in project.floors) {
      total += GeometryService.roomFaces(floor).length;
    }
    return total;
  }

  Future<void> _openProject(
    MeasureProject project, {
    int mode = 0, bool engineering = false,
    ElectricalWorkspaceView? electricalView,
  }) async {
    if (project.floors.isEmpty) {
      project.floors.add(FloorPlan(id: _id('f'), name: 'Этаж 1'));
      await _save();
    }
    await _rememberOpened(project);
    final resume = _rememberLastProject
        ? WorkspaceResume(await SharedPreferences.getInstance(), project.id)
        : null;
    if (!mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(builder: (_) => RecoveredProjectWorkspaceScreen(
          project: project,
          floor: resume?.floor(project.floors) ?? project.floors.first,
          resume: resume,
          onChanged: _save,
          initialMode: mode.clamp(0, 2),
          initialElectricalView: electricalView, initialEngineering: engineering,
        ),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openHomePage(Widget page) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => _PageBackGesture(child: page)),
    );
    if (mounted) setState(() {});
  }

  Future<void> _openHomeElectrical(MeasureProject project, ElectricalWorkspaceView view) =>
      _openProject(project, electricalView: view);

  Future<void> _openWorkspace(int mode) async {
    var project = _currentProject;
    if (project == null) {
      project = await _createProject(openAfterCreate: false);
    }
    if (project == null || !mounted) return;
    await _openProject(project, mode: mode);
  }

  Future<String?> _nameDialog({
    required String title,
    required String initial,
    String action = 'Сохранить',
  }) async {
    final controller = TextEditingController(text: initial);
    final result = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(labelText: 'Название'),
          onSubmitted: (value) =>
              Navigator.pop(dialogContext, value.trim()),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: Text(action),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<MeasureProject?> _createProject({
    String initialName = 'Квартира',
    bool openAfterCreate = true,
  }) async {
    if (_unreadable) {
      _message('Сначала восстановите повреждённое хранилище проектов.');
      return null;
    }
    final name = await _nameDialog(
      title: 'Новый проект',
      initial: initialName,
      action: 'Создать',
    );
    if (name == null || name.isEmpty) return null;
    final project = MeasureProject(
      id: _id('p'),
      name: name,
      floors: [FloorPlan(id: _id('f'), name: 'Этаж 1')],
    );
    setState(() => _projects.insert(0, project));
    try {
      await _save();
      await _rememberOpened(project);
      if (openAfterCreate && mounted) await _openProject(project);
      return project;
    } catch (error) {
      if (mounted) setState(() => _projects.remove(project));
      _error(error);
      return null;
    }
  }

  Future<void> _createAndScan() async {
    final project = await _createProject(
      initialName: 'Новый замер',
      openAfterCreate: false,
    );
    if (project == null || !mounted) return;
    final floor = project.floors.first;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ScanPlanScreen(floor: floor, onChanged: _save),
      ),
    );
    if (mounted) await _openProject(project);
  }

  Future<void> _importPlan() async {
    final project = await _createProject(
      initialName: 'Импорт плана',
      openAfterCreate: false,
    );
    if (project == null || !mounted) return;
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (_) => ScanPlanScreen(
          floor: project!.floors.first,
          onChanged: _save,
        ),
      ),
    );
    if (mounted) await _openProject(project);
  }

  Future<void> _importBackup() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json', 'zip'],
        allowMultiple: false,
      );
      if (picked == null) return;
      final file = picked.files.single;
      final bytes = await file.xFile.readAsBytes();
      final portable = file.name.toLowerCase().endsWith('.zip')
          ? ProjectBackupService.decodePortable(bytes)
          : null;
      final decoded = portable?.project ?? ProjectBackupService.decode(bytes);
      final newId = _id('p');
      final documents = portable == null ? null : await getApplicationDocumentsDirectory();
      final folder = documents == null ? null : Directory('${documents.path}/zamer_photos/$newId');
      if (folder != null && await folder.exists()) throw StateError('Повторите импорт');
      late final MeasureProject copy;
      try {
        copy = portable == null
            ? ProjectBackupService.importAsCopy(decoded, newId)
            : await portable.importAsCopy(newId, documents!);
        if (!mounted) throw StateError('Импорт прерван');
        await _store.save([copy, ..._projects]);
      } catch (_) {
        if (folder != null && await folder.exists()) {
          await folder.delete(recursive: true);
        }
        rethrow;
      }
      if (!mounted) return;
      setState(() {
        _projects.insert(0, copy);
        _unreadable = false;
      });
      await _rememberOpened(copy);
      _message('Проект восстановлен.');
    } catch (error) {
      _error(error);
    }
  }

  Future<void> _rename(MeasureProject project) async {
    if (project.id.startsWith(DemoProjectFactory.demoPrefix)) {
      _message('Демо-проект нельзя переименовать.');
      return;
    }
    final next = await _nameDialog(
      title: 'Переименовать проект',
      initial: project.name,
    );
    if (next == null || next.isEmpty || next == project.name) return;
    final previous = project.name;
    setState(() => project.name = next);
    try {
      await _save();
    } catch (error) {
      if (mounted) setState(() => project.name = previous);
      _error(error);
    }
  }

  Future<void> _duplicate(MeasureProject project) async {
    final copy = ProjectBackupService.importAsCopy(project, _id('p'));
    setState(() => _projects.insert(0, copy));
    try {
      await _save();
      await _rememberOpened(copy);
      _message('Создана копия проекта.');
    } catch (error) {
      if (mounted) setState(() => _projects.remove(copy));
      _error(error);
    }
  }

  Future<void> _delete(MeasureProject project) async {
    if (project.id.startsWith(DemoProjectFactory.demoPrefix)) {
      _message('Демо-проект можно скрыть в настройках Главной.');
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Удалить проект?'),
        content: Text('«${project.name}» будет удалён с устройства.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Удалить'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final index = _projects.indexOf(project);
    setState(() => _projects.remove(project));
    try {
      await _save();
    } catch (error) {
      if (mounted) setState(() => _projects.insert(index, project));
      _error(error);
      return;
    }
    try {
      final prefs = await SharedPreferences.getInstance();
      await WorkspaceResume.clear(prefs, projectId: project.id);
      if (_lastOpenedProjectId == project.id) {
        _lastOpenedProjectId = null;
        await prefs.remove(_lastOpenedProjectKey);
      }
    } catch (error) {
      if (mounted) _message('Проект удалён. Не удалось очистить настройки открытия.');
    }
  }

  Future<void> _sharePdf(MeasureProject project) async {
    if (project.floors.isEmpty) return;
    try {
      final floor = project.floors.length == 1
          ? project.floors.single
          : await showModalBottomSheet<FloorPlan>(
              context: context,
              backgroundColor: _surface,
              showDragHandle: true,
              builder: (sheet) => SafeArea(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    const ListTile(
                      title: Text('Какой этаж включить в PDF?'),
                      subtitle: Text('План и смета выбранного этажа'),
                    ),
                    for (final item in project.floors)
                      ListTile(
                        leading: const Icon(Icons.layers_outlined),
                        title: Text(item.name),
                        onTap: () => Navigator.pop(sheet, item),
                      ),
                  ],
                ),
              ),
            );
      if (!mounted || floor == null) return;
      await ReportService.shareFloorPdf(project, floor);
    } catch (error) {
      _error(error);
    }
  }

  Future<void> _projectMenu(MeasureProject project) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(spacing: 8, children: [
                for (final stage in ProjectStage.values)
                  ChoiceChip(label: Text(stage.label), selected: project.stage == stage, onSelected: (_) async {
                    Navigator.pop(sheetContext);
                    setState(() => project.stage = stage);
                    await _save();
                  }),
              ]),
              _SheetAction(
                icon: Icons.edit_outlined,
                label: 'Переименовать',
                onTap: () {
                  Navigator.pop(sheetContext);
                  _rename(project);
                },
              ),
              _SheetAction(
                icon: Icons.copy_all_outlined,
                label: 'Создать копию',
                onTap: () {
                  Navigator.pop(sheetContext);
                  _duplicate(project);
                },
              ),
              _SheetAction(
                icon: Icons.picture_as_pdf_outlined,
                label: 'PDF этажа',
                onTap: () {
                  Navigator.pop(sheetContext);
                  _sharePdf(project);
                },
              ),
              _SheetAction(
                icon: Icons.delete_outline_rounded,
                label: 'Удалить',
                destructive: true,
                onTap: () {
                  Navigator.pop(sheetContext);
                  _delete(project);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _filters() async {
    final value = await showModalBottomSheet<_ProjectFilter>(
      context: context,
      isScrollControlled: true,
      backgroundColor: _surface,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Фильтр проектов', style: ZamerTypography.h3),
              const SizedBox(height: 8),
              for (final item in _ProjectFilter.values)
                RadioListTile<_ProjectFilter>(
                  value: item,
                  groupValue: _filter,
                  title: Text(switch (item) {
                    _ProjectFilter.all => 'Все проекты',
                    _ProjectFilter.work => 'Только рабочие',
                    _ProjectFilter.demo => 'Только демо',
                      _ => ProjectStage.values.byName(item.name).label,
                  }),
                  onChanged: (next) => Navigator.pop(sheetContext, next),
                ),
            ],
          ),
        ),
      ),
    );
    if (value != null && mounted) setState(() => _filter = value);
  }

  Future<void> _openProfile() async {
    final project = _currentProject;
    if (project == null) {
      _message('Сначала создайте проект.');
      return;
    }
    await Navigator.push<void>(
      context,
      MaterialPageRoute<void>(
        builder: (profileContext) => MasterProfileScreen(
          project: project,
          projectCount: _availableProjects.length,
          onHome: () => Navigator.pop(profileContext),
          onOpenMeasure: () {
            Navigator.pop(profileContext);
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _openProject(project, mode: 0),
            );
          },
          onOpen3D: () {
            Navigator.pop(profileContext);
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _openProject(project, mode: 1),
            );
          },
          onOpenElevations: () {
            Navigator.pop(profileContext);
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _openProject(project, mode: 2),
            );
          },
        ),
      ),
    );
  }

  Future<void> _settings() async {
    var remember = _rememberLastProject;
    var demo = _showDemoProject;
    final destination = await showModalBottomSheet<int>(
      context: context, isScrollControlled: true, useSafeArea: true,
      backgroundColor: _surface,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheet) => SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final item in const [
                  (0, Icons.straighten, 'Замер'),
                  (2, Icons.map_outlined, 'Развёртки'),
                  (3, Icons.person_outline, 'Профиль'),
                ])
                  ListTile(leading: Icon(item.$2, color: ZamerColors.accent),
                    title: Text(item.$3), trailing: const Icon(Icons.chevron_right),
                    onTap: () => Navigator.pop(sheetContext, item.$1)),
                const Divider(),
                SwitchListTile(
                  title: const Text('Запоминать последний проект'),
                  subtitle: const Text('Включая этаж и слой замера'),
                  value: remember,
                  onChanged: (value) async {
                    setSheet(() => remember = value);
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool(_rememberLastProjectKey, value);
                    if (!value) {
                      await prefs.remove(_lastOpenedProjectKey);
                      await WorkspaceResume.clear(prefs);
                      _lastOpenedProjectId = null;
                    }
                    if (mounted) {
                      setState(() => _rememberLastProject = value);
                    }
                  },
                ),
                SwitchListTile(
                  title: const Text('Показывать демо-проект'),
                  value: demo,
                  onChanged: (value) async {
                    setSheet(() => demo = value);
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.setBool(_showDemoProjectKey, value);
                    if (!mounted) return;
                    setState(() {
                      _showDemoProject = value;
                      if (value && !_unreadable && !_projects.any(
                          (p) => p.id == DemoProjectFactory.projectId)) {
                        _projects.insert(0, DemoProjectFactory.create());
                      }
                    });
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (destination == 0) await _openWorkspace(0);
    if (destination == 2) await _openWorkspace(2);
    if (destination == 3) await _openProfile();
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  void _error(Object error) => _message('Не удалось выполнить операцию: $error');

  @override
  Widget build(BuildContext context) {
    final current = _currentProject;
    final visible = _visibleProjects;
    final filtered=_search.text.isNotEmpty||_filter!=_ProjectFilter.all;
    return PopScope(canPop:!filtered,onPopInvokedWithResult:(done,_){
      if(done||!filtered)return;
      FocusManager.instance.primaryFocus?.unfocus();
      if(_search.text.isNotEmpty){_search.clear();}else{setState(()=>_filter=_ProjectFilter.all);}
    },child:Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        bottom: false,
        child: _loading
            ? const ZLoadingState(title: 'Загружаем проекты')
            : RefreshIndicator(
                onRefresh: _load,
                child: ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                  children: <Widget>[
                    if (current == null) ...[
                      _Header(onSettings: _settings),
                      const SizedBox(height: 12),
                    ],
                    if (current == null)
                      ZEmptyState(
                        icon: Icons.home_work_outlined,
                        title: 'Рабочего проекта пока нет',
                        subtitle: 'Создайте проект или восстановите резервную копию.',
                        actionLabel: 'Создать проект',
                        onAction: () => _createProject(),
                      )
                    else
                      _ActiveProjectCard(
                        project: current,
                        area: _area(current),
                        rooms: _roomCount(current),
                        onOpen: () => _openProject(current),
                        onMore: () => _projectMenu(current),
                        onSettings: _settings,
                        onCalendar: () => _openHomePage(WorksScreen(project: current, onChanged: _saveFromPage)),
                        on3D: () => _openWorkspace(1),
                      ),
                    if (current != null) ...[
                      const SizedBox(height: 8),
                      Row(children: [
                        Expanded(child: Text('Рабочие инструменты', style: ZamerTypography.h3)),
                        const SizedBox(height: 36),
                      ]),
                      Row(children: [
                        Expanded(child: _CashmereHomeTile(
                          title: 'Электрика',
                          subtitle: '${current.floors.fold<int>(0, (n, f) => n + f.electricalPoints.length)} точек',
                          icon: Icons.power_outlined, artwork: _HomeArtwork.socket,
                          onTap: () => _openHomeElectrical(current, ElectricalWorkspaceView.pointsRoutes),
                        )),
                        const SizedBox(width: 8),
                        Expanded(child: _CashmereHomeTile(
                          title: 'Щит', subtitle: 'Компоновка',
                          icon: Icons.electrical_services_outlined, artwork: _HomeArtwork.board,
                          onTap: () => _openHomeElectrical(current, ElectricalWorkspaceView.board),
                        )),
                      ]),
                    ],
                    const SizedBox(height: 12),
                    if (current != null) ...[
                      Row(children: [
                        Expanded(child: _CashmereHomeTile(artwork: _HomeArtwork.wallet, title: 'Финансы', subtitle: financeCaption(current),
                        icon: Icons.account_balance_wallet_outlined,
                        onTap: () => _openHomePage(FinanceScreen(project: current, onChanged: _saveFromPage)))),
                        const SizedBox(width: 8),
                        Expanded(child: _CashmereHomeTile(title: 'Инженерия', subtitle: 'Сети',
                          artwork: _HomeArtwork.network, icon: Icons.plumbing_rounded,
                          onTap: () => _openProject(current, engineering: true))),
                      ]),
                      const SizedBox(height: 10),
                    ],

                    if (current != null) ...[
                      const SizedBox(height: 12),
                      _CashmereCalendar(project: current, onTap: () => _openHomePage(
                        WorksScreen(project: current, onChanged: _saveFromPage))),
                      const SizedBox(height: 16),
                      _RenovationOverview(
                        project: current,
                        onProgress: () => _openHomePage(WorksScreen(project: current, onChanged: _saveFromPage, initialControl: 0)),
                        onDocuments: () => _sharePdf(current),
                        onQuality: () => _openHomePage(WorksScreen(project: current, onChanged: _saveFromPage, initialControl: 2)),
                      ),
                    ],
                    const SizedBox(height: 24),
                    _QuickGrid(
                      onNew: () => _createProject(),
                      onScan: _createAndScan,
                      onImport: _importPlan,
                      onRestore: _importBackup,
                    ),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text('Недавние проекты', style: ZamerTypography.h2),
                        ),
                        TextButton(
                          onPressed: () async {
                            await Navigator.push<void>(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => const ProjectsScreen(),
                              ),
                            );
                            await _load();
                          },
                          child: const Text('Все'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    _SearchField(controller: _search, onFilter: _filters),
                    const SizedBox(height: 8),
                    if (visible.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 30),
                        child: Column(
                          children: [
                            if(filtered)TextButton.icon(onPressed:(){
                              _search.clear();
                              setState(()=>_filter=_ProjectFilter.all);
                            },icon:const Icon(Icons.filter_alt_off),label:const Text('Показать все проекты')),
                            const Icon(
                              Icons.history_rounded,
                              size: 48,
                              color: _muted,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Проектов по фильтру нет',
                              style: ZamerTypography.h3,
                            ),
                          ],
                        ),
                      )
                    else
                      for (final project in visible.take(5))
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: _ProjectRow(
                            project: project,
                            area: _area(project),
                            onOpen: () => _openProject(project),
                            onMore: () => _projectMenu(project),
                          ),
                        ),
                  ].asMap().entries.map((item) => _RevealTile(index: item.key, child: item.value)).toList(),
                ),
              ),
      ),
    ));
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onSettings});

  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) => Row(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(ZamerRadius.lg),
            child: Image.memory(
              HomeConceptAssets.logo,
              width: 38,
              height: 38,
              fit: BoxFit.cover,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('ЗАМЕР', style: ZamerTypography.h1),
                const SizedBox(height: 2),
                Text(
                  'Обмер • проект • рабочая документация',
                  style: ZamerTypography.bodySmall.copyWith(color: _muted),
                ),
              ],
            ),
          ),
          IconButton.filledTonal(
            tooltip: 'Настройки',
            onPressed: onSettings,
            icon: const Icon(Icons.tune_rounded),
          ),
        ],
      );
}

class _SearchField extends StatelessWidget {
  const _SearchField({required this.controller, required this.onFilter});

  final TextEditingController controller;
  final VoidCallback onFilter;

  @override
  Widget build(BuildContext context) => TextField(
        controller: controller,
        decoration: InputDecoration(
          hintText: 'Проект, адрес или заказчик…',
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: Row(mainAxisSize:MainAxisSize.min,children:[
            if(controller.text.isNotEmpty)IconButton(icon:const Icon(Icons.close),tooltip:'Очистить поиск',onPressed:controller.clear),
            IconButton(
            tooltip: 'Фильтр',
            onPressed: onFilter,
            icon: const Icon(Icons.tune_rounded),
          )]),
          filled: true,
          fillColor: _surface,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(ZamerRadius.lg),
            borderSide: const BorderSide(color: _outline),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(ZamerRadius.lg),
            borderSide: const BorderSide(color: _outline),
          ),
        ),
      );
}

class _ActiveProjectCard extends StatelessWidget {
  const _ActiveProjectCard({
    required this.project, required this.area, required this.rooms,
    required this.onOpen, required this.onMore, required this.on3D,
    required this.onSettings, required this.onCalendar,
  });
  final MeasureProject project;
  final double area;
  final int rooms;
  final VoidCallback onOpen, onMore, on3D, onSettings, onCalendar;

  @override
  Widget build(BuildContext context) {
    final photos = project.floors.expand((f) => f.roomMetas)
        .expand((r) => r.photoPaths).where((p) => File(p).existsSync());
    final photo = photos.firstOrNull;
    Widget cover() => Image.asset(HomeConceptAssets.currentProjectCover,
      fit: BoxFit.cover, filterQuality: FilterQuality.high, alignment: Alignment.center,
      errorBuilder: (_, _, _) => const ColoredBox(color: ZamerColors.surfaceHigh));
    return Material(
      color: _surface,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Positioned.fill(child: TweenAnimationBuilder<double>(
          tween: Tween(begin: 1.06, end: 1.0), duration: const Duration(milliseconds: 1250),
          curve: Curves.easeOutCubic,
          builder: (_, zoom, child) => Transform.scale(scale: zoom, child: child),
          child: photo != null
          ? Image.file(File(photo), fit: BoxFit.cover, errorBuilder: (_, _, _) => cover())
          : cover())),
        const Positioned.fill(child: DecoratedBox(decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter,
            stops: [0, .40, .78, 1],
            colors: [Color(0x55181512), Color(0x10181512), Color(0xC8181512), Color(0xFF181512)]),
        ))),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Container(width: 38, height: 38, decoration: BoxDecoration(
                color: const Color(0x66362F29), borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0x5577695B))),
                child: const Icon(Icons.home_work_outlined, size: 23)),
              const SizedBox(width: 9),
              Expanded(child: Text('ЗАМЕР', style: ZamerTypography.h3.copyWith(letterSpacing: 4, fontWeight: FontWeight.w800))),
              _HeroAction(icon: Icons.calendar_month_outlined, label: 'Календарь работ', onTap: onCalendar),
              const SizedBox(width: 5),
              _HeroAction(icon: Icons.menu_rounded, label: 'Меню и настройки', onTap: onSettings),
            ]),
            const SizedBox(height: 54),
            Row(children: [
              const Expanded(child: Text('ТЕКУЩИЙ ПРОЕКТ', style: TextStyle(
                fontSize: 10, letterSpacing: 1.6, fontWeight: FontWeight.w800,
                color: ZamerColors.cream))),
              _HeroAction(icon: Icons.more_horiz_rounded, label: 'Действия проекта', onTap: onMore),
            ]),
            Text(project.name, maxLines: 2, overflow: TextOverflow.ellipsis,
                style: ZamerTypography.h1.copyWith(fontSize: 28, height: 1.12, letterSpacing: -.65, fontWeight: FontWeight.w800)),
            const SizedBox(height: 7),
            Text('${area.toStringAsFixed(2)} м² · $rooms помещений',
                style: ZamerTypography.bodySmall.copyWith(color: ZamerColors.textPrimary)),
            if (project.address.isNotEmpty)
              Text(project.address, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: ZamerTypography.caption.copyWith(color: ZamerColors.textSecondary)),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: FilledButton(key: const ValueKey('home-continue-project'), onPressed: onOpen,
                style: FilledButton.styleFrom(backgroundColor: ZamerColors.accent,
                  foregroundColor: ZamerColors.accentInk, minimumSize: const Size(0, 50),
                  padding: const EdgeInsets.fromLTRB(14, 5, 5, 5), shape: const StadiumBorder()),
                child: Row(children: [
                  const Expanded(child: Text('Продолжить работу', maxLines: 1,
                    overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800))),
                  const SizedBox(width: 5),
                  Container(width: 35, height: 35, decoration: const BoxDecoration(color: ZamerColors.accentInk, shape: BoxShape.circle),
                    child: const Icon(Icons.arrow_forward_rounded, color: ZamerColors.accent, size: 21)),
                ]))),
              const SizedBox(width: 8),
              OutlinedButton.icon(onPressed: on3D,
                style: OutlinedButton.styleFrom(backgroundColor: const Color(0xBB362F29),
                  foregroundColor: ZamerColors.textPrimary, minimumSize: const Size(0, 50),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  side: const BorderSide(color: ZamerColors.outlineLight), shape: const StadiumBorder()),
                icon: const Icon(Icons.view_in_ar_outlined, size: 21), label: const Text('3D')),
            ]),
          ]),
        ),
      ]),
    );
  }
}

class _HeroAction extends StatelessWidget {
  const _HeroAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0x80362F29), shape: const CircleBorder(), clipBehavior: Clip.antiAlias,
    child: IconButton(tooltip: label, onPressed: onTap, icon: Icon(icon, size: 22),
      color: ZamerColors.textPrimary, constraints: const BoxConstraints.tightFor(width: 44, height: 44)),
  );
}

class _RenovationOverview extends StatelessWidget {
  const _RenovationOverview({required this.project, required this.onProgress,
    required this.onDocuments, required this.onQuality});
  final MeasureProject project;
  final VoidCallback onProgress, onDocuments, onQuality;

  @override
  Widget build(BuildContext context) {
    final summary = HomeRepairSummary.fromProject(project, DateTime.now());
    final progress = summary.progress;
    final next = summary.next;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        Expanded(child: Text('Ход ремонта', style: ZamerTypography.h3)),
        const SizedBox(height: 34),
      ]),
      Material(color: _surface, borderRadius: BorderRadius.circular(18), clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onProgress, child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(border: Border.all(color: _outline), borderRadius: BorderRadius.circular(18),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
              colors: [ZamerColors.surfaceHigh, ZamerColors.surface])),
          child: Column(children: [
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Готовность объекта', style: ZamerTypography.bodySmall),
                const SizedBox(height: 3),
                Text(summary.total == 0 ? '—' : '${(progress*100).round()}%',
                  style: ZamerTypography.h1.copyWith(color: ZamerColors.accent, fontSize: 34, height: 1.1)),
                const SizedBox(height: 4),
                Text(summary.total == 0 ? 'Работы пока не добавлены' : '${summary.completed} из ${summary.total} работ выполнено',
                  style: ZamerTypography.caption),
              ])),
              SizedBox(width: 62, height: 62, child: Stack(alignment: Alignment.center, children: [
                SizedBox.expand(child: TweenAnimationBuilder<double>(tween: Tween(begin: 0.0, end: progress.toDouble()), duration: const Duration(milliseconds: 700), curve: Curves.easeOutCubic, builder: (_, v, _) => CircularProgressIndicator(value: v, strokeWidth: 5,
                  strokeCap: StrokeCap.round, backgroundColor: ZamerColors.outlineLight.withValues(alpha: .35),
                  color: ZamerColors.accent))),
                Icon(progress >= 1 ? Icons.check_rounded : Icons.construction_outlined, size: 24, color: ZamerColors.accent),
              ])),
            ]),
            const Padding(padding: EdgeInsets.symmetric(vertical: 9), child: Divider(height: 1, color: _outline)),
            Row(children: [
              const Icon(Icons.handyman_outlined, color: ZamerColors.accent, size: 20),
              const SizedBox(width: 9),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(next?.title ?? (summary.total == 0 ? 'Составить план работ' : 'Нет активных работ'),
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: ZamerTypography.h5),
                Text(summary.active != null ? 'Текущая работа' : next != null ? 'Следующая работа' : 'Календарь и контроль',
                  style: ZamerTypography.caption),
              ])),
              const Icon(Icons.chevron_right_rounded, color: ZamerColors.accent),
            ]),
          ]),
        ))),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(child: _RepairMetric(title: 'Документация',
          value: 'Экспорт PDF', detail: 'Рабочий чертёж',
          icon: Icons.description_outlined, onTap: onDocuments)),
        const SizedBox(width: 8),
        Expanded(child: _RepairMetric(title: 'Контроль работ',
          value: '${summary.awaitingAcceptance} на приёмке', detail: 'Открытые замечания: ${summary.openIssues}',
          icon: Icons.fact_check_outlined, onTap: onQuality)),
      ]),
    ]);
  }
}

class _RepairMetric extends StatelessWidget {
  const _RepairMetric({required this.title, required this.value, required this.detail, required this.icon, required this.onTap});
  final String title, value, detail;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: _surface, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: _outline)),
    clipBehavior: Clip.antiAlias, child: InkWell(onTap: onTap, child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [Icon(icon, color: ZamerColors.accent, size: 22), const Spacer(),
          const Icon(Icons.arrow_outward_rounded, size: 15, color: ZamerColors.textMuted)]),
        const SizedBox(height: 8),
        Text(title, style: ZamerTypography.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 3),
        Text(value, style: ZamerTypography.h4.copyWith(color: ZamerColors.accent), maxLines: 1, overflow: TextOverflow.ellipsis),
        Text(detail, style: ZamerTypography.caption, maxLines: 2, overflow: TextOverflow.ellipsis),
      ]),
    )),
  );
}

class _CashmereHomeTile extends StatelessWidget {
  const _CashmereHomeTile({required this.title, required this.subtitle,
    required this.icon, required this.onTap, this.artwork});
  final _HomeArtwork? artwork;
  final String title, subtitle;
  final IconData icon;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ZPressEffect(
    child: Material(
      color: _surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: _outline)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Container(
        decoration: artwork == null ? null : BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight,
            colors: artwork == _HomeArtwork.socket
                ? const [ZamerColors.surfaceHighest, ZamerColors.surface]
                : const [ZamerColors.surfaceHigh, ZamerColors.surface])),
        padding: const EdgeInsets.all(12),
        child: artwork == null ? Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: ZamerTypography.h5),
            Text(subtitle, style: ZamerTypography.caption),
          ])),
          Icon(icon, size: 23, color: ZamerColors.accent),
        ]) : SizedBox(height: 66, child: Stack(children: [
          Positioned(right: -3, bottom: 0, child: SizedBox(width: 65, height: 62,
            child: CustomPaint(painter: _HomeArtworkPainter(artwork!)))),
          Positioned.fill(child: Padding(padding: const EdgeInsets.only(right: 48),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              FittedBox(fit:BoxFit.scaleDown,alignment:Alignment.centerLeft,
                child:Text(title,maxLines:1,
                  style: ZamerTypography.h5.copyWith(fontWeight: FontWeight.w800))),
              Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: ZamerTypography.caption),
              const Spacer(),
              const DecoratedBox(decoration: BoxDecoration(color: ZamerColors.accent, shape: BoxShape.circle),
                child: SizedBox(width: 23, height: 23,
                  child: Icon(Icons.arrow_forward_rounded, size: 16, color: ZamerColors.accentInk))),
            ]))),
        ])),
      )),
    ),
  );
}

class _CashmereCalendar extends StatefulWidget {
  const _CashmereCalendar({required this.project, required this.onTap});
  final MeasureProject project;
  final VoidCallback onTap;
  @override
  State<_CashmereCalendar> createState() => _CalendarState();
}
class _CalendarState extends State<_CashmereCalendar> {
  int offset = 1;
  @override
  Widget build(BuildContext context) {
    final project = widget.project;
    final onTap = widget.onTap;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final firstDay = DateTime(today.year, today.month, today.day - 1);
    final chosen = DateTime(firstDay.year,firstDay.month,firstDay.day+offset);
    final until = DateTime(chosen.year,chosen.month,chosen.day+1);
    final tasks = project.workBoard.tasks;
    final upcoming = tasks.where((t) => !t.complete && t.start.isBefore(until) && !t.finish.isBefore(chosen)).toList()
      ..sort((a,b) => a.start.compareTo(b.start));
    return Material(
      color: _surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20),
        side: const BorderSide(color: _outline)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(onTap: onTap, child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text('Календарь работ', style: ZamerTypography.h4)),
            Text('${chosen.day}.${chosen.month.toString().padLeft(2, '0')}',
              style: ZamerTypography.bodySmall),
            const Icon(Icons.chevron_right_rounded, color: ZamerColors.accent),
          ]),
          const SizedBox(height: 10),
          Row(children: [
            for (var i = 0; i < 7; i++)
              Expanded(child: Builder(builder: (_) {
                final day = DateTime(firstDay.year, firstDay.month, firstDay.day+i);
                final active = i == offset;
                final next = DateTime(day.year, day.month, day.day+1);
                final hasTask = tasks.any((t) => t.start.isBefore(next) &&
                    !t.finish.isBefore(day));
                final fg = active ? ZamerColors.accentInk : ZamerColors.textPrimary;
                return InkWell(onTap: () => setState(() => offset=i), child: AnimatedContainer(duration: const Duration(milliseconds: 220), margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(color: active ? ZamerColors.accent : Colors.transparent,
                    borderRadius: BorderRadius.circular(14)),
                  child: Column(children: [
                    Text(const ['Пн','Вт','Ср','Чт','Пт','Сб','Вс'][day.weekday-1],
                      style: TextStyle(fontSize: 10, color: fg)),
                    Text('${day.day}', style: TextStyle(color: fg, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Container(width: 4, height: 4, decoration: BoxDecoration(
                      color: hasTask ? (active ? fg : ZamerColors.accent) : Colors.transparent,
                      shape: BoxShape.circle)),
                  ])));
              })),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            const Icon(Icons.calendar_today_outlined, size: 16, color: ZamerColors.accent),
            const SizedBox(width: 7),
            Expanded(child: Text(upcoming.isEmpty ? 'Добавить задачу' : upcoming.first.title,
                maxLines: 1, overflow: TextOverflow.ellipsis, style: ZamerTypography.bodySmall)),
            const Icon(Icons.chevron_right_rounded, size: 18),
          ]),
        ]),
      )),
    );
  }
}

enum _HomeArtwork { socket, board, calendar, wallet, network }

/// Small relief illustrations, drawn from vectors so they stay crisp on
/// different Android densities. The board is an icon, not real equipment data.
class _HomeArtworkPainter extends CustomPainter {
  const _HomeArtworkPainter(this.kind);
  final _HomeArtwork kind;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.translate(size.width/2,size.height/2);
    final scale = size.shortestSide/64;
    canvas.scale(scale);
    canvas.rotate(kind == _HomeArtwork.socket ? -.15 : .04);
    void panel(Rect rect, double radius, Color top, Color bottom) {
      final shape = RRect.fromRectAndRadius(rect, Radius.circular(radius));
      canvas.drawRRect(shape.shift(const Offset(2,4)), Paint()..color=const Color(0x70000000));
      canvas.drawRRect(shape, Paint()..shader=LinearGradient(begin:Alignment.topLeft,
        end:Alignment.bottomRight,colors:[top,bottom]).createShader(rect));
      canvas.drawRRect(shape,Paint()..color=const Color(0x99FFF1DC)..style=PaintingStyle.stroke..strokeWidth=1);
    }
    const light=Color(0xFFFFEED7), mid=Color(0xFFBC9C7D), dark=Color(0xFF70503C);
    if(kind==_HomeArtwork.wallet || kind==_HomeArtwork.network){
      canvas.drawOval(const Rect.fromLTWH(-23,16,50,12),Paint()
        ..maskFilter=const MaskFilter.blur(BlurStyle.normal,4)
        ..color=const Color(0x99000000));
    }
    if(kind==_HomeArtwork.wallet){
      canvas.rotate(-.19);
      canvas.skew(-.11,0);
      panel(const Rect.fromLTWH(-26,-18,49,38),7,mid,dark);
      panel(const Rect.fromLTWH(-23,-21,38,19),3,mid,dark);
      canvas.save();
      canvas.rotate(-.12);
      panel(const Rect.fromLTWH(-18,-24,36,22),3,light,mid);
      canvas.drawRect(const Rect.fromLTWH(-18,-19,36,4),Paint()..color=dark);
      canvas.restore();
      for(int i=4;i>0;i--){
        final edge=RRect.fromRectAndRadius(Rect.fromLTWH(-26+i*.55,-12+i*.8,50,34),
          const Radius.circular(6));
        canvas.drawRRect(edge,Paint()..color=Color.lerp(dark,mid,i/5)!);
      }
      panel(const Rect.fromLTWH(-26,-12,50,34),6,light,const Color(0xFF99613D));
      canvas.drawLine(const Offset(-21,-10),const Offset(18,-10),
        Paint()..color=light..strokeWidth=1.3);
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-20,-5,12,8),
        const Radius.circular(2)),Paint()..color=const Color(0x44775236));
      final seam=Paint()..color=const Color(0x99755034)..strokeWidth=.9;
      for(double x=-20;x<18;x+=5){
        canvas.drawLine(Offset(x,18),Offset(x+3,18),seam);
      }
      panel(const Rect.fromLTWH(3,-4,25,15),6,const Color(0xFFB88B62),dark);
      canvas.drawCircle(const Offset(11,4),3.7,Paint()..color=dark);
      canvas.drawCircle(const Offset(11,3),3.3,Paint()..shader=const RadialGradient(
        center:Alignment(-.4,-.5),radius:.79,colors:[Colors.white,mid,dark])
        .createShader(const Rect.fromLTWH(7.7,-.3,6.6,6.6)));
      canvas.restore();
      return;
    }
    if(kind==_HomeArtwork.network){
      // Polished pipe, compression fittings and a valve wheel.
      void tube(double x,double y,double w,double h,Color a,Color b){
        final rect=Rect.fromLTWH(x,y,w,h);
        final shape=RRect.fromRectAndRadius(rect,const Radius.circular(2));
        canvas.drawRRect(shape.shift(const Offset(1,3)),Paint()..color=const Color(0x82000000));
        canvas.drawRRect(shape,Paint()..shader=LinearGradient(begin:Alignment.topCenter,end:Alignment.bottomCenter,
          colors:[mid,a,b,dark,mid],stops:const [0,.23,.62,.92,1]).createShader(rect));
      }
      canvas.rotate(-.15);
      tube(-28,3,56,14,light,mid);
      for(final x in [-22.0,13.0]){tube(x,0,9,20,light,mid);}
      for(final x in [-24.0,-16.0,12.0,20.0]){
        tube(x,-1,3,22,light,mid);
      }
      canvas.drawCircle(const Offset(1,12),12,Paint()..color=dark);
      canvas.drawCircle(const Offset(0,10),12,Paint()..shader=const RadialGradient(
        center:Alignment(-.43,-.55),radius:.83,
        colors:[Colors.white,light,mid,dark,mid],stops:[0,.16,.46,.85,1])
        .createShader(const Rect.fromLTWH(-12,-2,24,24)));
      tube(-7,-3,14,7,light,mid);
      panel(const Rect.fromLTWH(-4,-13,8,16),2,light,dark);
      tube(-8,-5,16,6,light,mid);
      for(final dy in [3.0,1.5,0.0]){
        final paint=Paint()..shader=LinearGradient(
          colors:dy==0?const [mid,light,Color(0xFFDD8653),light]:const [dark,mid,dark])
          .createShader(const Rect.fromLTWH(-16,-23,32,14))
          ..strokeWidth=4..style=PaintingStyle.stroke;
        canvas.drawOval(Rect.fromCenter(center:Offset(0,-16+dy),width:31,height:13),paint);
        canvas.drawLine(Offset(-15,-16+dy),Offset(15,-16+dy),paint);
      }
      canvas.drawCircle(const Offset(0,-16),3,Paint()..color=light);
      canvas.restore();
      return;
    }
    final body = Rect.fromLTWH(-26,-26,52,52);
    panel(body,9,const Color(0xFFF9E8D0),const Color(0xFFB5A08B));
    if (kind == _HomeArtwork.socket) {
      panel(const Rect.fromLTWH(-20,-20,40,40),7,const Color(0xFFEADDCB),const Color(0xFFCCB9A5));
      canvas.drawCircle(Offset.zero,15,Paint()..color=const Color(0xFF857563));
      canvas.drawCircle(const Offset(0,1),13,Paint()..color=const Color(0xFFE5D7C2));
      for(final x in [-5.0,5.0]) { canvas.drawCircle(Offset(x,0),2.6,Paint()..color=const Color(0xFF302821)); }
      canvas.drawRect(const Rect.fromLTWH(-2,-14,4,3),Paint()..color=const Color(0xFF766B60));
      canvas.drawRect(const Rect.fromLTWH(-2,11,4,3),Paint()..color=const Color(0xFF766B60));
    } else if (kind == _HomeArtwork.board) {
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-21,-20,42,40),const Radius.circular(4)),
        Paint()..color=const Color(0xFF76695C));
      for(var row=0;row<2;row++) {
        for(var col=0;col<5;col++) {
          final x=-19.0+col*7.9,y=-17.0+row*18;
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x,y,7,15),const Radius.circular(1.4)),
            Paint()..color=const Color(0xFFECE4D7));
          canvas.drawRect(Rect.fromLTWH(x+1.5,y+5,4,4),Paint()..color=const Color(0xFF363332));
          canvas.drawRect(Rect.fromLTWH(x+1,y+11,5,1.3),Paint()..color=const Color(0xFF9A5E48));
        }
      }
    } else {
      canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-24,-24,48,13),const Radius.circular(5)),
        Paint()..color=const Color(0xFF9F7857));
      for(final x in [-12.0,12.0]) { canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x-2,-30,4,11),
          const Radius.circular(2)),Paint()..color=const Color(0xFF594A3E)); }
      for(var row=0;row<3;row++) { for(var col=0;col<5;col++) {
        final active = row==1 && col==2;
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-19+col*8.0,-6+row*8.0,5.5,5.5),
          const Radius.circular(1.5)),Paint()..color=active?const Color(0xFF99613D):const Color(0xFFB8A18D));
      }}
    }
    canvas.restore();
  }
  @override
  bool shouldRepaint(covariant _HomeArtworkPainter oldDelegate) => oldDelegate.kind != kind;
}

class _Metric extends StatelessWidget {
  const _Metric({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: ZamerColors.gray300),
          const SizedBox(width: 5),
          Text(text, style: ZamerTypography.caption),
        ],
      );
}

class _QuickGrid extends StatelessWidget {
  const _QuickGrid({
    required this.onNew,
    required this.onScan,
    required this.onImport,
    required this.onRestore,
  });

  final VoidCallback onNew;
  final VoidCallback onScan;
  final VoidCallback onImport;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final items = <(IconData, String, String, VoidCallback)>[
      (Icons.add_rounded, 'Новый проект', 'Пустой или шаблон', onNew),
      (Icons.document_scanner_outlined, 'Сканировать', 'Фото или план БТИ', onScan),
      (Icons.upload_file_outlined, 'Импорт плана', 'PDF, DWG или фото', onImport),
      (Icons.settings_backup_restore_rounded, 'Восстановить', 'ZIP или JSON копия', onRestore),
    ];
    const shortLabels = ['Создать', 'Скан', 'Импорт', 'Восстановить'];
    return Row(children: [
      for (var i = 0; i < items.length; i++) ...[
        if (i > 0) const SizedBox(width: 6),
        Expanded(child: Tooltip(
          message: items[i].$2,
          child: ZPressEffect(child: Material(
            color: _surface,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: items[i].$4, child: SizedBox(
              height: 64,
              child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                Icon(items[i].$1, color: ZamerColors.cream, size: 23),
                const SizedBox(height: 5),
                Padding(padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: FittedBox(fit: BoxFit.scaleDown,
                    child: Text(shortLabels[i], style: ZamerTypography.caption))),
              ]),
            )),
          )),
        )),
      ],
    ]);
  }
}

class _ProjectRow extends StatelessWidget {
  const _ProjectRow({
    required this.project,
    required this.area,
    required this.onOpen,
    required this.onMore,
  });

  final MeasureProject project;
  final double area;
  final VoidCallback onOpen;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) => Material(
        color: _surface,
        borderRadius: BorderRadius.circular(ZamerRadius.lg),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
            decoration: BoxDecoration(
              border: Border.all(color: _outline),
              borderRadius: BorderRadius.circular(ZamerRadius.lg),
            ),
            child: Row(
              children: [
                const Icon(Icons.home_work_outlined, color: ZamerColors.beige),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        project.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: ZamerTypography.h4,
                      ),
                      const SizedBox(height: 3),
                      Text(
                        '${project.stage.label} • ${area.toStringAsFixed(1)} м²',
                        style: ZamerTypography.caption,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Действия проекта',
                  onPressed: onMore,
                  icon: const Icon(Icons.more_horiz_rounded),
                ),
              ],
            ),
          ),
        ),
      );
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({
    required this.icon,
    required this.label,
    required this.onTap,
    this.destructive = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool destructive;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(
          icon,
          color: destructive ? Colors.redAccent : ZamerColors.textSecondary,
        ),
        title: Text(
          label,
          style: TextStyle(
            color: destructive ? Colors.redAccent : ZamerColors.textPrimary,
          ),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      );
}

class _RevealTile extends StatelessWidget {
  const _RevealTile({required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: const Duration(milliseconds: 640),
    tween: Tween(begin:0.0,end:1.0),
    curve: Interval(index.clamp(0,12)*.034,1, curve:Curves.easeOutCubic),
    builder: (_,v,c)=>Opacity(opacity:v,child:Transform.translate(offset:Offset(0,18*(1-v)),child:c)),
    child:child);
}

/// Only standalone lists get edge navigation. CAD and camera gestures
/// remain owned by their editors.
class _PageBackGesture extends StatefulWidget {
  const _PageBackGesture({required this.child});
  final Widget child;
  @override
  State<_PageBackGesture> createState()=>_PageBackGestureState();
}
class _PageBackGestureState extends State<_PageBackGesture>{
  double travel=0;
  bool active=false;
  @override
  Widget build(BuildContext context)=>GestureDetector(
    excludeFromSemantics:true,
    onHorizontalDragDown:(d){
      active=d.localPosition.dx<=24;
      travel=0;
    },
    onHorizontalDragUpdate:(d){
      if(active)travel+=d.delta.dx;
    },
    onHorizontalDragCancel:()=>active=false,
    onHorizontalDragEnd:(d){
      if(active && travel>=65 && (d.primaryVelocity??0)>=-50 &&
         ModalRoute.of(context)?.isCurrent==true){
        Navigator.of(context).maybePop();
      }
      active=false;
    },
    child:widget.child,
  );
}

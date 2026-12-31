import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';

class ProjectStore {
  static const _key = 'zamer_projects_v3';
  static const _backupKey = 'zamer_projects_v3_backup';
  static const _reserve='zamer_projects_v3_reserve';
  static Future<void>? _pendingSave;

  Future<ProjectLoadResult> loadWithStatus() async {
    await _pendingSave?.catchError((Object _) {});
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    final primary = _parse(raw);
    if (primary != null) return ProjectLoadResult(primary);
    final backup = _parse(prefs.getString(_backupKey));
    if (backup != null) return ProjectLoadResult(backup, recovered: true);
    final reserve=_parse(prefs.getString(_reserve));
    if(reserve!=null)return ProjectLoadResult(reserve,recovered:true);
    if ((raw == null || raw.isEmpty)&&!prefs.containsKey(_backupKey)&&!prefs.containsKey(_reserve)) return const ProjectLoadResult([], fresh: true);
    return const ProjectLoadResult([], unreadable: true);
  }

  Future<List<MeasureProject>> load() async => (await loadWithStatus()).projects;

  static List<MeasureProject>? _parse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map((e) => MeasureProject.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();
    } catch (_) {
      return null;
    }
  }

  Future<void> save(List<MeasureProject> projects) async {
    // Capture the state now, before another edit mutates these same objects.
    final snapshot = jsonEncode(projects.map((e) => e.toJson()).toList());
    final previous = _pendingSave;
    final write = previous == null ? _write(snapshot)
        : previous.catchError((Object _) {}).then((_) => _write(snapshot));
    _pendingSave = write;
    try {
      await write;
    } finally {
      if (identical(_pendingSave, write)) _pendingSave = null;
    }
  }

  Future<void> _write(String snapshot) async {
    final prefs = await SharedPreferences.getInstance();
    final old = prefs.getString(_key);
    if (old == snapshot) return;
    try {
      final backup=prefs.getString(_backupKey);
      final validOld=_parse(old)!=null;
      if(validOld&&_parse(backup)!=null&&!await prefs.setString(_reserve,backup!)){
        throw StateError('Ошибка сохранения второй резервной копии');
      }
      if (validOld && !await prefs.setString(_backupKey, old!)) {
        throw StateError('Не удалось создать резервную копию проектов');
      }
      if (!await prefs.setString(_key, snapshot)) {
        throw StateError('Не удалось сохранить проекты');
      }
    } catch (_) {
      // SharedPreferences updates its cache before the platform write.
      // A retry must compare against disk, not a rejected in-memory value.
      await prefs.reload();
      rethrow;
    }
  }
}

class ProjectLoadResult {
  const ProjectLoadResult(this.projects, {this.recovered = false, this.unreadable = false, this.fresh = false});
  final List<MeasureProject> projects;
  final bool recovered;
  final bool unreadable;
  final bool fresh;
}

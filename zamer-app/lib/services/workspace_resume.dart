import 'package:shared_preferences/shared_preferences.dart';

import '../application/workspace_session.dart';
import 'plan_viewport_link.dart';
import '../models/models.dart';

/// Local navigation only. No pending gesture or tool enters the project file.
class WorkspaceResume {
  WorkspaceResume(this.prefs, this.projectId);

  final SharedPreferences prefs;
  final String projectId;

  static const _prefix = 'zamer.workspace.v1.';
  String get _root =>
      '$_prefix${Uri.encodeComponent(projectId).replaceAll('.', '%2E')}.';
  String get _floor => '${_root}floor';
  String _layer(String id) => '${_root}layer.${Uri.encodeComponent(id)}';

  String _view(String id)=>'${_root}view.${Uri.encodeComponent(id)}';
  PlanViewportSnapshot? viewport(String id) {
    final raw=prefs.get(_view(id));
    if(raw is! String)return null;
    final values=raw.split(',').map(double.tryParse).toList();
    if(values.length!=3||values.any((x)=>x==null||!x.isFinite))return null;
    final scale=values[2]!;
    if(scale<PlanViewportSnapshot.minPixelsPerMm||scale>PlanViewportSnapshot.maxPixelsPerMm)return null;
    return PlanViewportSnapshot(centerXMm:values[0]!,centerYMm:values[1]!,pixelsPerMm:scale);
  }
  Future<void> saveView(String id,PlanViewportSnapshot v) async {
    if(!v.valid)return;
    try{
      final raw='${v.centerXMm},${v.centerYMm},${v.pixelsPerMm}';
      if(prefs.get(_view(id))!=raw)await prefs.setString(_view(id),raw);
    }catch(_){ /* Camera preferences are optional. */ }
  }

  FloorPlan floor(List<FloorPlan> floors) {
    final id = prefs.get(_floor);
    return floors.firstWhere((f) => f.id == id, orElse: () => floors.first);
  }

  WorkspaceDomain domain(String floorId) {
    final value = prefs.get(_layer(floorId));
    return WorkspaceDomain.values.firstWhere(
      (d) => d.name == value,
      orElse: () => WorkspaceDomain.plan,
    );
  }

  Future<void> remember(String floorId, WorkspaceDomain domain) async {
    try {
      await Future.wait([
        if (prefs.get(_floor) != floorId) prefs.setString(_floor, floorId),
        if (prefs.get(_layer(floorId)) != domain.name)
          prefs.setString(_layer(floorId), domain.name),
      ]);
    } catch (_) {
      // Navigation preferences can be discarded without losing project data.
    }
  }

  static Future<void> clear(
    SharedPreferences prefs, {
    String? projectId,
  }) async {
    final prefix = projectId == null
        ? _prefix
        : WorkspaceResume(prefs, projectId)._root;
    for (final key in prefs.getKeys().where((k) => k.startsWith(prefix))) {
      await prefs.remove(key);
    }
  }
}

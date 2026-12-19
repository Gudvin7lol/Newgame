import '../models/electrical_design_draft.dart';
import '../models/models.dart';
import 'electrical_design_engine.dart';
import 'electrical_load_presets.dart';
import 'geometry_service.dart';

String electricalWatts(double? watts) {
  if (watts == null) return '—';
  if (watts >= 1000) return '${(watts / 1000).toStringAsFixed(2).replaceAll('.', ',')} кВт';
  return '${watts.toStringAsFixed(watts == watts.roundToDouble() ? 0 : 1).replaceAll('.', ',')} Вт';
}

/// Installed and demand powers have separate completeness flags.
class ElectricalGroupTotals {
  ElectricalGroupTotals(ElectricalDesignResult result, [ElectricalLineProposal? line]) {
    final ids = line?.pointIds ?? [
      ...result.consumers.keys,
      for (final issue in result.issues)
        if (issue.code == 'MISSING_CONSUMER_CLASS') issue.subjectId!,
    ];
    for (final id in ids) {
      final c = result.consumers[id];
      if (c?.installedWatts == null) {
        missingWatts++;
      } else {
        installed += c!.installedWatts!;
      }
      if (c?.calculatedWatts == null) {
        missing.add(id);
      } else {
        demand += c!.calculatedWatts!;
      }
      if (c?.estimated == true) estimates++;
    }
    count = ids.length;
  }

  int count = 0, missingWatts = 0, estimates = 0;
  double installed = 0, demand = 0;
  final missing = <String>{};

  String get power => count == 0 || count == missingWatts ? '—' :
      '${electricalWatts(installed)}${missingWatts > 0 ? '*' : ''}';
  String get calculated => count == 0 || count == missing.length ? '—' :
      '${electricalWatts(demand)}${missing.isNotEmpty ? '*' : ''}';
}

/// Derive useful room names without ever saving a generated room key as a lock.
class ElectricalGroupNames {
  ElectricalGroupNames(FloorPlan floor) {
    for (final p in floor.electricalPoints) {
      points[p.id] = p;
    }
    var number = 0;
    for (final face in GeometryService.roomFaces(floor)) {
      number++;
      final meta = floor.roomMetaByKey(face.key);
      final title = meta?.name.trim() ?? '';
      rooms[meta?.id ?? face.key] = rooms[face.key] =
          title.isEmpty ? 'Комната $number' : title;
    }
  }

  final points = <String, ElectricalPoint>{};
  final rooms = <String, String>{};

  String point(String id) {
    final p = points[id]!;
    return p.label.trim().isEmpty ? p.type.label : p.label.trim();
  }

  String line(ElectricalLineProposal line, ElectricalDesignResult result) {
    final first = line.pointIds.first;
    final c = result.consumers[first]!;
    if (c.lockedLineId != null) return c.lockedLineId!;
    if (line.critical || c.isDedicated || c.threePhase ||
        line.kind == ElectricalConsumerKind.dedicated || line.kind == ElectricalConsumerKind.critical) {
      return point(first);
    }
    final kind = line.kind == ElectricalConsumerKind.lighting ? 'Свет' :
        c.catalogId == 'socket_kitchen' ? 'Фартук' : 'Розетки';
    final location = line.roomId.isEmpty ? point(first) : rooms[line.roomId] ?? line.roomId;
    final n = int.tryParse(line.id.split(':').last) ?? 1;
    return '$kind · $location${line.id.startsWith('auto:') && n > 1 ? ' · $n' : ''}';
  }
}

/// Speculative edits are kept off the floor until the user applies them.
class ElectricalAutoGroups {
  ElectricalAutoGroups(this.floor) : names = ElectricalGroupNames(floor),
      design = ElectricalDesignDraft.fromJson(
          (floor.electricalDesignDraft ?? ElectricalDesignDraft()).toJson()) {
    for (final p in floor.electricalPoints) {
      if (design.consumers.containsKey(p.id) || p.powerW != 0) continue;
      final guess = _suggest(p);
      if (guess != null) suggestions[p.id] = guess;
    }
    refresh();
  }

  final FloorPlan floor;
  final ElectricalGroupNames names;
  final ElectricalDesignDraft design;
  final suggestions = <String, ElectricalConsumerDraft>{};
  late ElectricalDesignResult result;
  late ElectricalGroupTotals totals;
  bool useEstimates = false;

  void refresh() {
    result = ElectricalDesignEngine.calculate(floor, design);
    totals = ElectricalGroupTotals(result);
  }

  void setEstimates(bool enabled) {
    useEstimates = enabled;
    for (final entry in suggestions.entries) {
      if (enabled) {
        design.consumers.putIfAbsent(entry.key, () => entry.value);
      } else if (identical(design.consumers[entry.key], entry.value)) {
        design.consumers.remove(entry.key);
      }
    }
    refresh();
  }

  void edit(ElectricalConsumerDraft value) {
    value.validate();
    design.consumers[value.pointId] = value;
    suggestions.remove(value.pointId);
    refresh();
  }

  ElectricalConsumerDraft initial(String id) => design.consumers[id] ??
      ElectricalConsumerDraft(pointId: id,
        kind: result.consumers[id]?.kind ?? ElectricalConsumerKind.unknown,
        installedWatts: result.consumers[id]?.installedWatts);

  // Exact labels only. Never assign a generic power to unidentified appliances.
  static ElectricalConsumerDraft? _suggest(ElectricalPoint p) {
    final lamp = p.type == ElectricalPointType.ceilingLight || p.type == ElectricalPointType.wallLight;
    final socket = p.type == ElectricalPointType.socket || p.type == ElectricalPointType.frame;
    final outlets = p.modules.where((m) => m == ElectricalModuleType.socket220).length;
    if (!lamp && !socket && p.type != ElectricalPointType.appliance) return null;
    if (socket && outlets == 0) return null;
    final label = p.label.trim().toLowerCase();
    final device = switch (label) {
      'холодильник' => 'fridge',
      'стиральная машина' => 'washer',
      'духовой шкаф' => 'oven',
      'посудомойка' || 'посудомоечная машина' => 'dishwasher',
      'бойлер' => 'boiler',
      'кондиционер' => 'ac_unit',
      'тёплый пол' || 'теплый пол' => 'floor_heat',
      _ => null,
    };
    final id = lamp ? 'light_point' : device ?? (socket ?
        (label == 'фартук кухни' || label == 'фартук' ? 'socket_kitchen' : 'socket_std') : null);
    final preset = ElectricalDeviceCatalog.find(id);
    if (preset == null) return null;
    final quantity = preset.kind == ElectricalConsumerKind.sockets ? outlets : 1;
    return ElectricalConsumerDraft(pointId: p.id, catalogId: preset.id,
      kind: preset.kind, installedWatts: preset.watts * quantity,
      demandFactor: preset.factor, isDedicated: preset.dedicated,
      isNonSwitchable: preset.critical, isWetZone: preset.wet,
      threePhase: preset.threePhase, estimated: true);
  }
}

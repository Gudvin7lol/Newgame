import 'dart:convert';

import '../models/electrical_design_draft.dart';
import '../models/electrical_network.dart';
import '../models/electrical_route_3d.dart';
import '../models/models.dart';
import 'electrical_auto_groups.dart';
import 'electrical_plan_tools.dart';
import 'electrical_design_engine.dart';
import 'electrical_route_service.dart';

class CableProposal {
  CableProposal(this.circuit, this.cable, this.path, this.measurement, this.manual);
  final ElectricalCircuitRecord circuit;
  final ElectricalCableRecord cable;
  final ElectricalRoute3d path;
  final ElectricalRouteMeasurement measurement;
  final bool manual;

  double get verticalMm {
    var total = 0.0;
    for (var i = 1; i < path.vertices.length; i++) {
      total += (path.vertices[i].zMm - path.vertices[i - 1].zMm).abs();
    }
    return total;
  }
}

/// Explicit preview of radial cable geometry. No inferred core connections,
/// junctions, cable type, switch wiring or interpretation of legacy polylines.
class ElectricalAutoRoutes {
  ElectricalAutoRoutes(this.floor)
      : names = ElectricalGroupNames(floor),
        sourceJson = jsonEncode(floor.toJson()),
        height = floor.defaultHeightMm,
        design = ElectricalDesignEngine.calculate(floor,
            floor.electricalDesignDraft ?? ElectricalDesignDraft()) {
    if (names.points.length != floor.electricalPoints.length) {
      throw const FormatException('Проверь повторяющиеся идентификаторы точек.');
    }
    final existing = floor.electricalNetwork;
    for (final c in existing?.cables ?? <ElectricalCableRecord>[]) {
      occupied.addAll([c.fromPointId, c.toPointId]);
    }
    for (final line in design.lines) {
      for (final id in line.pointIds) {
        if (occupied.contains(id)) {
          skipped++;
        } else if (names.points[id]!.type != ElectricalPointType.panel) {
          targets[id] = line;
          selected.add(id);
        }
      }
    }
    if (panels.length == 1) panelId = panels.single.id;
    rebuild();
  }

  final FloorPlan floor;
  final String sourceJson;
  final ElectricalGroupNames names;
  final ElectricalDesignResult design;
  final occupied = <String>{};
  final targets = <String, ElectricalLineProposal>{};
  final selected = <String>{};
  final routes = <String, CableProposal>{};
  final errors = <String, String>{};
  final _manual = <String, (ElectricalRoute3d, double?)>{};
  int skipped = 0;
  String? panelId;
  double height;
  double floorLevel = 0;
  double? reserveMm;
  bool ceiling = true, xFirst = true;
  final specs = <String,String>{};
  double get z => ceiling ? height : floorLevel;
  ElectricalInstallationMethod get method => ceiling
      ? ElectricalInstallationMethod.aboveCeiling : ElectricalInstallationMethod.inFloor;

  List<ElectricalPoint> get panels => floor.electricalPoints
      .where((p) => p.type == ElectricalPointType.panel).toList();
  bool get hasManual => _manual.isNotEmpty;
  Iterable<CableProposal> get included => routes.entries
      .where((entry) => selected.contains(entry.key)).map((entry) => entry.value);
  double get length => included.fold<double>(0, (v, r) => v + r.measurement.geometricMm);
  double get vertical => included.fold<double>(0, (v, r) => v + r.verticalMm);
  double? get withReserve => included.any((r) => r.measurement.reserveMm == null)
      ? null : included.fold<double>(0, (v, r) => v + r.measurement.procurementLengthMm!);
  bool get ready => panelId != null && selected.isNotEmpty && selected.every(routes.containsKey);

  void changePanel(String id) {
    if (!panels.any((p) => p.id == id)) throw const FormatException('Щит не найден.');
    if (id == panelId) return;
    panelId = id;
    _manual.clear();
    rebuild();
  }

  void edit(String id, ElectricalRoute3d route, double? reserve) {
    final old = routes[id];
    if (old == null || route.id != old.path.id ||
        route.fromPointId != panelId || route.toPointId != id) {
      throw const FormatException('Концы трассы изменились.');
    }
    ElectricalRouteService.measure(floor, route, reserveMm: reserve);
    _manual[id] = (ElectricalRoute3d.fromJson(route.toJson()), reserve);
    selected.add(id);
    rebuild();
  }

  void reset(String id) {
    _manual.remove(id);
    rebuild();
  }

  void rebuild() {
    routes.clear();
    errors.clear();
    final panel = panelId;
    if (panel == null) return;
    final network = floor.electricalNetwork;
    final usedCables = {...?network?.cables.map((c) => c.id)};
    final usedPaths = {...?network?.routes3d.map((r) => r.id),
      for (final c in network?.cables ?? <ElectricalCableRecord>[])
        if (c.route3dId != null) c.route3dId!};
    final groups = <String, ElectricalCircuitRecord>{};
    String unique(Set<String> used, String base) {
      var candidate = base;
      var index = 1;
      while (!used.add(candidate)) {
        candidate = '$base-${++index}';
      }
      return candidate;
    }

    for (final entry in targets.entries) {
      final id = entry.key, line = entry.value;
      final circuit = groups.putIfAbsent(line.id, () {
        final signature = jsonEncode([panel,line.id,line.pointIds]);
        final key = 'draft27-${base64Url.encode(utf8.encode(signature))}';
        final kind = line.kind == ElectricalConsumerKind.lighting
            ? ElectricalCircuitKind.lighting : ElectricalCircuitKind.power;
        final name = names.line(line, design);
        return ElectricalCircuitRecord(id: key, name: name,
            sourcePanelPointId: panel, kind: kind);
      });
      try {
        final existing = network?.circuits.where((c) => c.id == circuit.id).toList() ?? [];
        if (existing.length > 1 || (existing.isNotEmpty &&
            (existing.single.sourcePanelPointId != panel || existing.single.kind != circuit.kind ||
             existing.single.name != circuit.name))) {
          throw const FormatException('Группа в журнале изменена. Проверь её вручную.');
        }
        final manual = _manual[id];
        final cableId = unique(usedCables, 'c27-${Uri.encodeComponent(id)}');
        final cable = ElectricalCableRecord(id: cableId, circuitId: circuit.id,
          fromPointId: panel, toPointId: id,
          cableSpec: specs[id] ?? (line.threePhase ? null :
              line.kind == ElectricalConsumerKind.lighting ? PlanCables.light :
              line.kind == ElectricalConsumerKind.sockets ? PlanCables.socket : null),
          explicitReserveMm: manual == null ? reserveMm : manual.$2,
          description: 'Черновик от щита · ${names.point(id)}');
        final pathId = unique(usedPaths, 'route-$cableId');
        final path = manual?.$1 ?? ElectricalRouteService.planeCandidate(floor, cable,
            planeZMm: z, planeMethod: method, xFirst: xFirst, routeId: pathId, followPoints:true);
        if (path.id != pathId) throw const FormatException('Изменился идентификатор трассы.');
        final measurement = ElectricalRouteService.measure(floor, path,
            reserveMm: cable.explicitReserveMm);
        routes[id] = CableProposal(circuit, cable, path, measurement, manual != null);
      } on FormatException catch (e) {
        errors[id] = e.message;
      }
    }
  }

  ElectricalNetwork apply() {
    if (sourceJson != jsonEncode(floor.toJson())) {
      throw const FormatException('План изменился. Открой трассы заново.');
    }
    if (!ready) throw const FormatException('Проверь выбранные трассы.');
    final network = ElectricalNetwork.fromJson((floor.electricalNetwork ?? ElectricalNetwork()).toJson());
    for (final r in included) {
      if (!network.circuits.any((c) => c.id == r.circuit.id)) {
        network.circuits.add(ElectricalCircuitRecord.fromJson(r.circuit.toJson()));
      }
      network.cables.add(ElectricalCableRecord.fromJson(r.cable.toJson()));
      ElectricalRouteService.upsertForCable(floor, network, r.cable.id, r.path,
          reserveMm: r.measurement.reserveMm);
    }
    return network;
  }
}

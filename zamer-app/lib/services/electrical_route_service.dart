import '../models/electrical_network.dart';
import '../models/electrical_route_3d.dart';
import '../models/models.dart';

/// Geometric measurements only, never electrical safety approval or an
/// estimate of cable capacity, installation feasibility or procurement.
class ElectricalRouteMeasurement {
  const ElectricalRouteMeasurement({
    required this.geometricMm,
    required this.reserveMm,
    required this.legLengthsMm,
  });
  final double geometricMm;
  final double? reserveMm;
  final List<double> legLengthsMm;
  double? get procurementLengthMm =>
      reserveMm == null ? null : geometricMm + reserveMm!;
}

class ElectricalRouteService {
  const ElectricalRouteService._();

  static ElectricalRouteVertex endpoint(ElectricalPoint point) =>
      ElectricalRouteVertex(
        xMm: point.xMm, yMm: point.yMm, zMm: point.heightMm,
      );

  static ElectricalRouteVertex step(
    ElectricalRouteVertex from, String axis, double signedMm,
  ) {
    if (!signedMm.isFinite || signedMm == 0 || signedMm.abs() > 10000000) {
      throw const FormatException('Введите ненулевой размер участка в мм.');
    }
    return switch (axis) {
      'X' => ElectricalRouteVertex(
          xMm: from.xMm + signedMm, yMm: from.yMm, zMm: from.zMm),
      'Y' => ElectricalRouteVertex(
          xMm: from.xMm, yMm: from.yMm + signedMm, zMm: from.zMm),
      'Z' => ElectricalRouteVertex(
          xMm: from.xMm, yMm: from.yMm, zMm: from.zMm + signedMm),
      _ => throw const FormatException('Неизвестная ось участка.'),
    };
  }

  /// Orthogonal geometric candidate, not an obstacle-aware route.
  /// Plane Z is explicitly entered relative to finished floor, never guessed.
  static ElectricalRoute3d planeCandidate(FloorPlan floor,ElectricalCableRecord cable,{
    required double planeZMm,required ElectricalInstallationMethod planeMethod,
    required bool xFirst,required String routeId,
    bool followPoints=false,
    List<ElectricalRouteVertex> waypoints=const [],
  }){
    if(!planeZMm.isFinite||planeZMm.abs()>10000000||
        ![ElectricalInstallationMethod.inFloor,ElectricalInstallationMethod.aboveCeiling].contains(planeMethod)){
      throw const FormatException('Укажи допустимую высоту и слой трассы.');
    }
    final starts=floor.electricalPoints.where((p)=>p.id==cable.fromPointId).toList();
    final ends=floor.electricalPoints.where((p)=>p.id==cable.toPointId).toList();
    if(starts.length!=1||ends.length!=1)throw const FormatException('Не найдены однозначные концы кабеля.');
    final a=endpoint(starts.single),b=endpoint(ends.single);
    final vertices=<ElectricalRouteVertex>[a];
    final methods=<ElectricalInstallationMethod>[];
    void add(double x,double y,double z,ElectricalInstallationMethod method){
      final v=ElectricalRouteVertex(xMm:x,yMm:y,zMm:z);
      if(vertices.last.distanceTo(v)<=.001)return;
      vertices.add(v);methods.add(method);
    }
    // A vertical segment's installation method is not inferred from the XY layer.
    add(a.xMm,a.yMm,planeZMm,ElectricalInstallationMethod.unspecified);
    for(final target in [...waypoints,b]){
      if(!target.finite)throw const FormatException('Недопустимый угол трассы.');
      final last=vertices.last;
      if(xFirst){
        add(target.xMm,last.yMm,planeZMm,planeMethod);
      }else{
        add(last.xMm,target.yMm,planeZMm,planeMethod);
      }
      add(target.xMm,target.yMm,planeZMm,planeMethod);
    }
    add(b.xMm,b.yMm,b.zMm,ElectricalInstallationMethod.unspecified);
    final route=ElectricalRoute3d(id:routeId,fromPointId:cable.fromPointId,toPointId:cable.toPointId,
      vertices:vertices,methods:methods,source:ElectricalPathSource.unspecified,
      followPlaneMm:followPoints && waypoints.isEmpty ? planeZMm : null,followXFirst:xFirst,
      note:'Геометрический черновик. Препятствия, монтажные зоны и способ вертикальных участков не проверены.');
    measure(floor,route);
    return route;
  }

  /// All dimensions are project-world mm, never pixels or a screen scale.
  static ElectricalRouteMeasurement measure(
    FloorPlan floor,
    ElectricalRoute3d route, {
    double? reserveMm,
  }) {
    if (route.id.trim().isEmpty ||
        route.fromPointId == route.toPointId ||
        route.vertices.length < 2 ||
        route.methods.length != route.vertices.length - 1) {
      throw const FormatException('Не закончена геометрия кабельной трассы.');
    }
    final a = floor.electricalPoints
        .where((p) => p.id == route.fromPointId).firstOrNull;
    final b = floor.electricalPoints
        .where((p) => p.id == route.toPointId).firstOrNull;
    if (a == null || b == null) {
      throw const FormatException('Концевая точка трассы удалена.');
    }
    if (reserveMm != null &&
        (!reserveMm.isFinite || reserveMm < 0 || reserveMm > 10000000)) {
      throw const FormatException('Укажите допустимый монтажный запас.');
    }
    if (route.vertices.any((v) => !v.finite ||
        v.xMm.abs() > 10000000 || v.yMm.abs() > 10000000 ||
        v.zMm.abs() > 10000000)) {
      throw const FormatException('В трассе есть недопустимые координаты.');
    }
    if (route.vertices.first.distanceTo(endpoint(a)) > .5 ||
        route.vertices.last.distanceTo(endpoint(b)) > .5) {
      throw const FormatException(
          'Точки или высоты изменились: перепроверьте концы трассы.');
    }
    final lengths = <double>[];
    for (var i = 1; i < route.vertices.length; i++) {
      final prev = route.vertices[i - 1];
      final next = route.vertices[i];
      final dx = (next.xMm - prev.xMm).abs();
      final dy = (next.yMm - prev.yMm).abs();
      final dz = (next.zMm - prev.zMm).abs();
      if ([dx, dy, dz].where((n) => n > .001).length != 1) {
        throw FormatException(
            'Участок $i должен идти строго по одной оси X, Y или Z.');
      }
      final length = prev.distanceTo(next);
      if (!length.isFinite || length < .001) {
        throw const FormatException('Обнаружен участок нулевой длины.');
      }
      lengths.add(length);
    }
    return ElectricalRouteMeasurement(
      geometricMm: lengths.fold(0.0, (a, b) => a + b),
      reserveMm: reserveMm,
      legLengthsMm: lengths,
    );
  }

  /// Recalculate once on commit, never on a drag frame. Keep the route id,
  /// reserve and the original plane. Do not straighten manual or measured runs.
  static int followMovedPoints(FloorPlan floor) {
    final network=floor.electricalNetwork;
    if(network==null) return 0;
    final points={for(final p in floor.electricalPoints) p.id:p};
    final paths={for(final r in network.routes3d) r.id:r};
    final replacements=<ElectricalRoute3d>[];
    for(final cable in network.cables) {
      final r=paths[cable.route3dId];
      if(r==null || r.followPlaneMm==null || r.source!=ElectricalPathSource.unspecified ||
         r.vertices.length<2 || r.fromPointId!=cable.fromPointId || r.toPointId!=cable.toPointId) continue;
      final a=points[r.fromPointId], b=points[r.toPointId];
      if(a==null || b==null || (endpoint(a).distanceTo(r.vertices.first)<=.001 &&
          endpoint(b).distanceTo(r.vertices.last)<=.001)) continue;
      if(network.cables.where((c)=>c.route3dId==r.id).length!=1) continue;
      final z=r.followPlaneMm!;
      final method=r.methods.where((m)=>m==ElectricalInstallationMethod.aboveCeiling ||
        m==ElectricalInstallationMethod.inFloor).firstOrNull ??
        (z>0?ElectricalInstallationMethod.aboveCeiling:ElectricalInstallationMethod.inFloor);
      replacements.add(planeCandidate(floor,cable,planeZMm:z,planeMethod:method,
          xFirst:r.followXFirst,routeId:r.id,followPoints:true));
    }
    for(final r in replacements) {
      network.routes3d[network.routes3d.indexOf(paths[r.id]!)]=r;
    }
    return replacements.length;
  }

  static ElectricalRouteMeasurement measureCable(
    FloorPlan floor, ElectricalCableRecord cable,
  ) {
    final network = floor.electricalNetwork;
    final route = network?.routes3d.where(
        (r) => r.id == cable.route3dId).firstOrNull;
    if (route == null ||
        (route.fromPointId != cable.fromPointId &&
         route.toPointId != cable.fromPointId) ||
        (route.fromPointId != cable.toPointId &&
         route.toPointId != cable.toPointId)) {
      throw const FormatException('Кабель не связан с подходящей 3D-трассой.');
    }
    return measure(floor, route, reserveMm: cable.explicitReserveMm);
  }

  /// Replace an existing route only if no other cable uses that same route,
  /// preventing an edit to one cable from silently moving another cable.
  static void upsertForCable(
    FloorPlan floor,
    ElectricalNetwork draft,
    String cableId,
    ElectricalRoute3d route, {
    double? reserveMm,
  }) {
    final cable = draft.cables.where((c) => c.id == cableId).firstOrNull;
    if (cable == null) {
      throw const FormatException('Кабель удалён из схемы.');
    }
    if (route.fromPointId != cable.fromPointId ||
        route.toPointId != cable.toPointId) {
      throw const FormatException('Трасса не соответствует концам кабеля.');
    }
    measure(floor, route, reserveMm: reserveMm);
    final same = draft.routes3d.where((r) => r.id == route.id).firstOrNull;
    if (same != null && draft.cables.any(
      (c) => c.id != cableId && c.route3dId == route.id)) {
      throw const FormatException(
          'Общая трасса используется другим кабелем. Создайте отдельную копию.');
    }
    final path = ElectricalRoute3d.fromJson(route.toJson());
    final existingIndex = draft.routes3d.indexWhere((r) => r.id == path.id);
    if (existingIndex < 0) {
      draft.routes3d.add(path);
    } else {
      draft.routes3d[existingIndex] = path;
    }
    cable.route3dId = path.id;
    cable.explicitReserveMm = reserveMm;
  }

  static void clearCableRoute(ElectricalNetwork draft, String cableId) {
    final cable = draft.cables.where((c) => c.id == cableId).firstOrNull;
    if (cable == null) {
      throw const FormatException('Кабель удалён из схемы.');
    }
    final former = cable.route3dId;
    cable.route3dId = null;
    cable.explicitReserveMm = null;
    if (former != null && !draft.cables.any((c) => c.route3dId == former)) {
      draft.routes3d.removeWhere((r) => r.id == former);
    }
  }
}

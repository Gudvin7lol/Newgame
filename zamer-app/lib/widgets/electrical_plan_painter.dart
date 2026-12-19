import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../services/electrical_trace.dart';
import '../models/electrical_network.dart';

import '../models/models.dart';
import '../services/electrical_plan_dimension.dart';
import '../services/electrical_light_rooms.dart';
import '../services/electrical_room_geometry.dart';
import 'electrical_icon_assets.dart';
import '../services/electrical_route_service.dart';
import '../services/electrical_crossing_service.dart';

class ElectricalPlanPainter extends CustomPainter {
  ElectricalPlanPainter({
    required this.floor,
    required this.scale,
    required this.origin,
    this.selectedPointId,
    this.batchSelectedIds = const <String>{},
    this.faceMarkers = false,
    this.cornerDimensions = false,
    this.logicalLightGroup,
    this.lightRooms,
    this.draftChannels = const <String, int>{},
    this.focusCableId,
    this.litCircuits=const <String>{},
    this.measureCableId,
    this.controllerBadges = const <String, String>{},
    this.controllerPath = const <String>[],
    this.checkedControllers = const <String>{},
    this.previewFocus = const <ElectricalLightGroup>[],
    this.lightModePointIds,
    this.busyLightIds = const <String>{},
    this.lightPreview=false,
    this.separateGlow=false,
    this.previewLightIds=const <String>{},
    this.previewUnlinkedIds = const <String>{},
    this.previewLightLevels=const <String,double>{},
    this.previewControllerIds=const <String>{},
    this.previewActiveControllerIds=const <String>{},
    this.wireStartPointId,
    this.darkMode = false,
    this.overlayOnly = false,
    this.showLegacyLines = true,
    this.signalOnly,
    this.show3dRoutes = false,
    this.showCrossings = false,
    this.circuitFilterId,
    this.visiblePointTypes,
    this.showPointLabels = true,
    this.highlightNamedGroup = false,
    this.avoidLabelCollisions = false,
    this.detailedMountingDimensions = false,
    this.iconAssets,
    this.showMountingDimensions = false,
    this.reservedRect,
    this.reveal,
    this.cableTags=false,
  }):super(repaint:reveal);
  final Animation<double>? reveal;
  final bool cableTags;

  final bool separateGlow;
  final ElectricalIconAssets? iconAssets;
  final bool showMountingDimensions;
  final Rect? reservedRect;
  final FloorPlan floor;
  final double scale;
  final Offset origin;
  final String? selectedPointId;
  final Set<String> batchSelectedIds;
  final bool faceMarkers;
  final bool cornerDimensions;
  final ElectricalLightGroup? logicalLightGroup;
  final String? focusCableId;
  final Set<String> litCircuits;
  final String? measureCableId;
  final ElectricalLightRooms? lightRooms;
  final Map<String, int> draftChannels;
  final Map<String, String> controllerBadges;
  final List<String> controllerPath;
  final Set<String> checkedControllers;
  final List<ElectricalLightGroup> previewFocus;
  final Set<String>? lightModePointIds;
  final Set<String> busyLightIds;
  final bool lightPreview;
  final Map<String,double> previewLightLevels;
  final Set<String> previewUnlinkedIds;
  final Set<String> previewLightIds,previewControllerIds,previewActiveControllerIds;
  final String? wireStartPointId;
  final bool darkMode;
  /// Retain CAD flooring, furniture, walls below electrical layer.
  final bool overlayOnly;
  /// Legacy drawing is never a proof of physical cable connectivity.
  final bool showLegacyLines;
  final bool? signalOnly;
  final bool show3dRoutes;
  final bool showCrossings;
  final String? circuitFilterId;
  /// Visual-only filter: hidden points remain in the project model.
  final Set<ElectricalPointType>? visiblePointTypes;
  final bool showPointLabels;
  final bool highlightNamedGroup;
  final bool avoidLabelCollisions;
  final bool detailedMountingDimensions;

  Offset p(double x, double y) => origin + Offset(x * scale, y * scale);

  Offset marker(ElectricalPoint point) => p(point.xMm,point.yMm) +
    (faceMarkers ? ElectricalRoomGeometry.markerOffset(floor,point,scale) : Offset.zero);

  @override
  void paint(Canvas canvas, Size size) {
    if (!overlayOnly) canvas.drawRect(Offset.zero & size, Paint()
      ..color = darkMode ? const Color(0xFF1D1F23) : const Color(0xFFF7F8FA));

    if (!overlayOnly) for (final wall in floor.walls) {
      final a = floor.nodeById(wall.startNodeId);
      final b = floor.nodeById(wall.endNodeId);
      if (a == null || b == null) continue;
      final paint = Paint()
        ..color = wall.demolition ? const Color(0xFFE89AA1) :
            (darkMode ? const Color(0xFFCFDBD8) : const Color(0xFF31363C))
        ..strokeWidth = math.max(2, wall.thicknessMm * scale)
        ..strokeCap = StrokeCap.square;
      canvas.drawLine(p(a.xMm, a.yMm), p(b.xMm, b.yMm), paint);
    }

    final byId = {for (final e in floor.electricalPoints) e.id: e};
    if (showLegacyLines) for (final run in floor.electricalRuns) {
      final a = byId[run.startPointId];
      final b = byId[run.endPointId];
      if (a == null || b == null) continue;
      final pa = p(a.xMm, a.yMm);
      final pb = p(b.xMm, b.yMm);
      final paint = Paint()
        ..color = selectedPointId!=null && (a.id==selectedPointId||b.id==selectedPointId||
            (byId[selectedPointId]?.circuit.trim().isNotEmpty==true &&
             [a.circuit,b.circuit].contains(byId[selectedPointId]?.circuit)))
          ? const Color(0xffffd18f) : darkMode ? const Color(0xFF6BBDED) : const Color(0xFF3867A8)
        ..strokeWidth = a.id==selectedPointId||b.id==selectedPointId?3.5:2
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(pa.dx, pa.dy);
      if (run.routeMode == 'orthogonal') path.lineTo(pb.dx, pa.dy);
      path.lineTo(pb.dx, pb.dy);
      canvas.drawPath(path, paint);
    }

    if (show3dRoutes) _drawPhysicalRoutes(canvas, size);
    if (showCrossings) _drawCrossings(canvas, size);

    final selectedPoint = floor.electricalPoints.where((e) => e.id == selectedPointId &&
      (visiblePointTypes == null || visiblePointTypes!.contains(e.type))).firstOrNull;
    final selectedGroup = selectedPoint?.circuit.trim() ?? '';
    final selectedWall = selectedPoint?.wallId == null ? null : floor.wallById(selectedPoint!.wallId!);
    if (selectedWall != null) {
      final a = floor.nodeById(selectedWall.startNodeId);
      final b = floor.nodeById(selectedWall.endNodeId);
      if (a != null && b != null) canvas.drawLine(p(a.xMm, a.yMm), p(b.xMm, b.yMm),
        Paint()..color = const Color(0x55FFC28C)
          ..strokeWidth = math.max(3.0, selectedWall.thicknessMm * scale)
          ..strokeCap = StrokeCap.square);
    }

    if (lightRooms != null) {
      for (final room in lightRooms!.rooms) {
        if (room.available.isEmpty) continue;
        final count = room.available.where(batchSelectedIds.contains).length;
        final full = count == room.available.length;
        final color = full ? const Color(0xFF76F1BE)
            : count > 0 ? const Color(0xFFFFCF84) : const Color(0xFFFFE6C6);
        final path = Path()..addPolygon([
          for (final v in room.face.innerPolygon) p(v.x, v.y),
        ], true);
        canvas.drawPath(path, Paint()..color = color.withValues(alpha: full ? .23 : count > 0 ? .15 : .055));
        canvas.drawPath(path, Paint()..color = color.withValues(alpha: count > 0 ? .95 : .7)
          ..strokeJoin = StrokeJoin.round..style = PaintingStyle.stroke
          ..strokeWidth = count > 0 ? 2.2 : 1.2);
      }
    }
    if (lightPreview) {
      canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0x730E1118));
    }
    for (var i = 1; i < controllerPath.length; i++) {
      final a = byId[controllerPath[i - 1]], b = byId[controllerPath[i]];
      if (a == null || b == null) continue;
      final start = marker(a), delta = marker(b) - start;
      final length = delta.distance;
      if (length < 1) continue;
      final u = delta / length;
      final ink = Paint()..color = const Color(0xFFFFE2AF)..strokeWidth = 2.2;
      for (var x = 0.0; x < length; x += 10) {
        canvas.drawLine(start + u * x, start + u * math.min(length, x + 5), ink);
      }
    }
    for (final logical in [
      if (logicalLightGroup != null) logicalLightGroup!,
      ...previewFocus,
    ]) {
      for(final ref in logical.controllers){
        final controller=byId[ref.pointId];
        if(controller==null)continue;
        for(final id in logical.lightIds){
          final light=byId[id];
          if(light==null)continue;
          final a=marker(controller),b=marker(light);
          final delta=b-a,length=delta.distance;
          if(length<1)continue;
          final u=delta/length;
          final ink = Paint()
            ..color = previewLightIds.contains(id)
                ? const Color(0xFFFFDB75) : const Color(0xFFE0CAFF)
            ..strokeWidth = 1.8;
          for(var x=0.0;x<length;x+=11){
            canvas.drawLine(a+u*x,a+u*math.min(length,x+6),ink);
          }
        }
      }
    }
    final occupiedLabels = <Rect>[
      if (avoidLabelCollisions && reservedRect != null) reservedRect!,
      if (avoidLabelCollisions)
        for (final point in floor.electricalPoints)
          if (visiblePointTypes == null || visiblePointTypes!.contains(point.type))
            Rect.fromCenter(center: marker(point),
              width: math.max(38.0, point.modules.length * 18.0 + 10),
              height: 38),
    ];
    for (final point in floor.electricalPoints) {
      if (visiblePointTypes != null && !visiblePointTypes!.contains(point.type)) continue;
      if (lightModePointIds != null && !lightModePointIds!.contains(point.id)) continue;
      final lamp = point.type == ElectricalPointType.ceilingLight ||
          point.type == ElectricalPointType.wallLight;
      final axis = p(point.xMm, point.yMm);
      final pos = marker(point);
      if(!separateGlow && lightPreview && previewLightIds.contains(point.id)){
        final level=(previewLightLevels[point.id]??1.0).clamp(0.0,1.0).toDouble();
        final radius=(scale*650).clamp(38.0,95.0).toDouble();
        canvas.drawCircle(pos,radius,Paint()..shader=RadialGradient(
          colors:[const Color(0xFFFFD45A).withValues(alpha:.70*level),
            const Color(0xFFFFD45A).withValues(alpha:.33*level),const Color(0x00FFD45A)],
          stops:const [0,.45,1],
        ).createShader(Rect.fromCircle(center:pos,radius:radius)));
      }
      final batchSelected = batchSelectedIds.contains(point.id);
      final selected = point.id == selectedPointId || point.id == wireStartPointId || batchSelected;
      if (batchSelected) {
        canvas.drawCircle(pos, 18, Paint()..color = const Color(0x55FFC28C));
        canvas.drawCircle(pos, 18, Paint()..color = const Color(0xFFFFC28C)
          ..style = PaintingStyle.stroke..strokeWidth = 2);
      }
      var angle = 0.0;
      final wall = point.wallId == null ? null : floor.wallById(point.wallId!);
      if (wall != null) {
        final a = floor.nodeById(wall.startNodeId);
        final b = floor.nodeById(wall.endNodeId);
        if (a != null && b != null) angle = math.atan2(b.yMm - a.yMm, b.xMm - a.xMm);
      }
      final normal = ElectricalRoomGeometry.sideNormal(floor, point);
      if (normal != null && faceMarkers) {
        canvas.drawLine(axis, pos, Paint()..color = const Color(0xFFFFC28C).withValues(alpha: selected ? .95 : .65)..strokeWidth = selected ? 1.8 : 1.2);
        canvas.drawCircle(axis, 2.5, Paint()..color = const Color(0xFFFFC28C));
      } else if (normal != null) {
        final tip = pos + normal * 23;
        final tangent = Offset(-normal.dy, normal.dx);
        final color = const Color(0xFFFFC28C);
        canvas.drawLine(pos+normal*12,tip,Paint()..color=color..strokeWidth=2);
        final arrow = Path()..moveTo(tip.dx,tip.dy)
          ..lineTo((tip-normal*6+tangent*4).dx,(tip-normal*6+tangent*4).dy)
          ..lineTo((tip-normal*6-tangent*4).dx,(tip-normal*6-tangent*4).dy)..close();
        canvas.drawPath(arrow,Paint()..color=color);
      }
      if (highlightNamedGroup && !selected && selectedGroup.isNotEmpty &&
          point.circuit.trim() == selectedGroup) {
        canvas.drawCircle(pos, 18, Paint()..color = const Color(0x55FFC28C));
        canvas.drawCircle(pos, 18, Paint()..color = const Color(0xFFFFC28C)
          ..strokeWidth = 1.4..style = PaintingStyle.stroke);
      }
      final muted = lamp && ((lightPreview && !previewLightIds.contains(point.id)) ||
          busyLightIds.contains(point.id));
      _symbol(canvas, pos, point, selected, angle: angle, muted: muted);
      final channel = draftChannels[point.id];
      if (lamp && channel != null) {
        final at = pos + const Offset(12, -12);
        final active = lightPreview ? previewLightIds.contains(point.id) : batchSelected;
        canvas.drawCircle(at, 9, Paint()..color = const Color(0xFF2C2520));
        canvas.drawCircle(at, 8, Paint()..color = active
            ? const Color(0xFFFFDC94) : const Color(0xFFE0D2FF));
        final label = TextPainter(text: TextSpan(text: '$channel',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800,
              color: Color(0xFF2A211D))), textDirection: TextDirection.ltr)..layout();
        label.paint(canvas, at - Offset(label.width / 2, label.height / 2));
        label.dispose();
      } else if (!lightPreview && logicalLightGroup != null && lamp &&
          !busyLightIds.contains(point.id) && !(lightRooms?.unplaced.contains(point.id) ?? false)) {
        final at = pos + const Offset(12, -12);
        canvas.drawCircle(at, 7, Paint()..color = batchSelected
            ? const Color(0xFF00794F) : const Color(0xFF493A2B));
        final pen = Paint()..color = Colors.white..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round..style = PaintingStyle.stroke;
        if (batchSelected) {
          canvas.drawPath(Path()..moveTo(at.dx-3, at.dy)
              ..relativeLineTo(2, 2)..relativeLineTo(4, -4), pen);
        } else {
          canvas.drawLine(at-const Offset(3,0), at+const Offset(3,0), pen);
          canvas.drawLine(at-const Offset(0,3), at+const Offset(0,3), pen);
        }
      }
      if(lightPreview && previewControllerIds.contains(point.id)){
        final color=previewActiveControllerIds.contains(point.id)?const Color(0xFF8CFFB4):const Color(0xFFBDA5FF);
        canvas.drawCircle(pos,18,Paint()..color=color..style=PaintingStyle.stroke..strokeWidth=1.5);
        canvas.drawCircle(pos+const Offset(13,-13),4,Paint()..color=color);
      }
      if (lightPreview && previewUnlinkedIds.contains(point.id)) {
        final badge = pos + const Offset(12, -12);
        canvas.drawCircle(badge, 7, Paint()..color = const Color(0xFF30271F));
        canvas.drawCircle(badge, 6, Paint()..color = const Color(0xFFFFCF93));
        final pen = Paint()..color = const Color(0xFF372514)..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(badge - const Offset(3, 0), badge + const Offset(3, 0), pen);
        canvas.drawLine(badge - const Offset(0, 3), badge + const Offset(0, 3), pen);
      }
      final code = controllerBadges[point.id];
      if (code != null) {
        final at = pos + Offset(pos.dx > size.width - 24 ? -13 : 13,
            pos.dy < 24 ? 13 : -13);
        final checked = checkedControllers.contains(point.id);
        final color = checked ? const Color(0xFF8CFFB4) : switch (code) {
          'П' => const Color(0xFFDED2FF),
          'К' => const Color(0xFF8CE4ED),
          '–' => const Color(0xFFBCB9B8),
          _ => const Color(0xFFFFD49E),
        };
        final label = TextPainter(text: TextSpan(text: checked ? '✓' : code,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800,
              color: Color(0xFF211A19))), textDirection: TextDirection.ltr)..layout();
        final width=math.max(18.0,label.width+7);
        final rect=RRect.fromRectAndRadius(Rect.fromCenter(center:at,width:width,height:18),const Radius.circular(9));
        canvas.drawRRect(rect.inflate(1),Paint()..color=const Color(0xFF2C2520));
        canvas.drawRRect(rect,Paint()..color=color);
        label.paint(canvas, at - Offset(label.width / 2, label.height / 2));
        label.dispose();
      }
      if(lightPreview && previewLightIds.contains(point.id)){
        canvas.drawCircle(pos,17,Paint()..color=const Color(0xFFFFD45A).withValues(alpha:(previewLightLevels[point.id]??1.0).clamp(0.0,1.0).toDouble())..style=PaintingStyle.stroke..strokeWidth=2);
      }
      if (measureCableId==null && (point.id == selectedPointId || showMountingDimensions) && point.wallId == null &&
          (point.type == ElectricalPointType.ceilingLight || point.type == ElectricalPointType.junctionBox)) {
        for (final base in ElectricalRoomGeometry.lightBases(floor,point)) {
          final start = p(base.dx,base.dy);
          final stroke = Paint()..color=const Color(0xFFFFD1A0)..strokeWidth=1.3;
          canvas.drawLine(start,pos,stroke);
          canvas.drawCircle(start,2.4,stroke);
          final value = (Offset(point.xMm,point.yMm)-base).distance.round();
          final mid=(start+pos)/2;
          _dimensionText(canvas, '$value мм', mid);
        }
      }

      if (showPointLabels && point.label.isNotEmpty && point.id != selectedPointId && !showMountingDimensions) {
        final tp = TextPainter(
          text: TextSpan(text: point.label, style: TextStyle(fontSize: 10,
            color: darkMode ? const Color(0xFFF0E6D8) : const Color(0xFF1E2329),
            fontWeight: FontWeight.w600)),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: 120);
        if (!avoidLabelCollisions) {
          tp.paint(canvas, pos + const Offset(9, -18));
        } else {
          final bounds = (Offset.zero & size).deflate(4);
          final candidates = <Offset>[
            pos + Offset(16, -tp.height - 18),
            pos + Offset(-tp.width - 18, -tp.height / 2),
            pos + Offset(18, -tp.height / 2),
            pos + Offset(-tp.width / 2, 20),
            pos + Offset(-tp.width / 2, -tp.height - 20),
          ];
          for (final at in candidates) {
            final rect = at & Size(tp.width, tp.height);
            if (!bounds.contains(rect.topLeft) ||
                !bounds.contains(rect.bottomRight) ||
                occupiedLabels.any((r) => r.overlaps(rect.inflate(3)))) continue;
            canvas.drawRRect(RRect.fromRectAndRadius(rect.inflate(2),
              const Radius.circular(3)), Paint()..color = const Color(0xE2222428));
            tp.paint(canvas, at);
            occupiedLabels.add(rect);
            break;
          }
        }
      }
    }
    if(measureCableId!=null && show3dRoutes) {
      _cableDimensions(canvas,size);
    } else {
      _drawDimensions(canvas, size);
    }
  }

  /// Shared by painting and tap handling: the visible number is the hit target.
  List<ElectricalDimensionLayout> dimensionLayouts(Size size) {
    if(measureCableId!=null) return [];
    final result = <ElectricalDimensionLayout>[];
    final occupied = <Rect>[
      if (reservedRect != null) reservedRect!,
      for (final point in floor.electricalPoints)
        if (visiblePointTypes == null || visiblePointTypes!.contains(point.type))
          Rect.fromCenter(center: cornerDimensions ? marker(point) : p(point.xMm, point.yMm),
              width: 38, height: 38),
    ];
    final points = floor.electricalPoints.toList()
      ..sort((a, b) => a.id == selectedPointId ? -1 : b.id == selectedPointId ? 1 : 0);
    for (final point in points) {
      if (point.id != selectedPointId && !showMountingDimensions) continue;
      if (visiblePointTypes != null && !visiblePointTypes!.contains(point.type)) continue;
      if ((point.type == ElectricalPointType.ceilingLight ||
          point.type == ElectricalPointType.junctionBox) && point.wallId == null) continue;
      final saved = ElectricalPlanDimension.resolve(floor, point);
      final d = cornerDimensions
        ? (saved?.problem != null ? saved : ElectricalPlanDimension.roomCornerPreview(floor,point))
        : saved ?? (detailedMountingDimensions ? ElectricalPlanDimension.axisPreview(floor, point) : null);
      final center = p(point.xMm, point.yMm);
      final a = d == null ? center : p(d.base.dx, d.base.dy);
      final b = d == null ? center : p(d.center.dx, d.center.dy);
      final delta = b - a;
      final normal = delta.distance < .01 ? const Offset(0, -1)
          : Offset(delta.dy, -delta.dx) / delta.distance;
      final sideNormal = detailedMountingDimensions
          ? ElectricalRoomGeometry.sideNormal(floor, point) : null;
      final shift = (sideNormal ?? normal) * (cornerDimensions ? 12 : detailedMountingDimensions ? 30 : 42);
      Rect place(Offset at, double width) {
        final w = math.min(width, math.max(1.0, size.width - 8));
        Rect fit(Offset pos) => Rect.fromLTWH(
          (pos.dx - w / 2).clamp(4.0, math.max(4.0, size.width - w - 4)).toDouble(),
          (pos.dy - 12).clamp(4.0, math.max(4.0, size.height - 28)).toDouble(), w, 24);
        if (detailedMountingDimensions) {
          // Local placement only: never send a mounting label across the room.
          // Try both sides of the anchor and keep the nearest available rect.
          final offsets = <Offset>[Offset.zero,
            const Offset(0, -29), const Offset(0, 29),
            const Offset(-32, 0), const Offset(32, 0),
            const Offset(-32, -29), const Offset(32, -29),
            const Offset(-32, 29), const Offset(32, 29),
            const Offset(0, -58), const Offset(0, 58),
            const Offset(-64, 0), const Offset(64, 0)];
          if (point.id == selectedPointId) {
            // Search a finer local grid for the selected point. A clipped
            // label near a viewport edge may need a small diagonal offset.
            Rect? best;
            var bestDistance = 72.001;
            for (var dx = -72; dx <= 72; dx += 4) {
              for (var dy = -72; dy <= 72; dy += 4) {
                if (dx * dx + dy * dy > 72 * 72) continue;
                final rect = fit(at + Offset(dx.toDouble(), dy.toDouble()));
                final distance = (rect.center - at).distance;
                if (distance > 72 || distance >= bestDistance ||
                    occupied.any((r) => r.overlaps(rect.inflate(3)))) continue;
                best = rect;
                bestDistance = distance;
              }
            }
            if (best != null) {
              occupied.add(best);
              return best;
            }
            return Rect.zero;
          }
          for (final offset in offsets) {
            final rect = fit(at + offset);
            if ((rect.center - at).distance > 72 ||
                occupied.any((r) => r.overlaps(rect.inflate(3)))) continue;
            occupied.add(rect);
            return rect;
          }
          return Rect.zero;
        }
        var rect = fit(at);
        for (var step = 0; step < 24 && occupied.any((r) => r.overlaps(rect.inflate(3))); step++) {
          final direction = step.isEven ? -1.0 : 1.0;
          rect = fit(at + Offset(0, direction * ((step ~/ 2) + 1) * 29));
        }
        if (occupied.any((r) => r.overlaps(rect.inflate(3)))) return Rect.zero;
        occupied.add(rect);
        return rect;
      }
      final valid = d != null && d.problem == null;
      final distanceText = valid ? '${d.distanceMm.round()} мм${!cornerDimensions && d.preview ? ' · ось' : ''}'
          : d?.problem != null ? 'Привязка устарела' : 'Задать привязку';
      final name = point.label.trim().isEmpty ? point.type.label : point.label.trim();
      final target = point.modules.length > 1 ? 'центр рамки' : 'центр';
      result.add(ElectricalDimensionLayout(pointId: point.id, a: a, b: b,
        lineA: a + shift, lineB: b + shift, valid: valid,
        distanceText: distanceText,
        distanceRect: cornerDimensions && valid
            ? place((a+b)/2 + shift + (sideNormal ?? normal)*10, 68)
            : place((a + b) / 2 + shift, valid ? (d.preview ? 116 : 82) : 132),
        heightText: cornerDimensions ? 'Высота ${point.heightMm.round()} мм' : 'h ${point.heightMm.round()} мм',
        pointCenter: center, preview: d?.preview ?? false,
        heightRect: place(center + const Offset(0, 44), cornerDimensions ? 108 : detailedMountingDimensions ? 86 : 100),
        baseText: valid ? (cornerDimensions ? d.baseName : detailedMountingDimensions
            ? (d.preview ? (d.baseName.startsWith('Начало') ? 'Начало · ось' : 'Конец · ось') : '${d.baseName}${d.finished ? ' · чистовая' : ' · ось'}')
            : '$name · ${d.baseName} → $target${d.finished ? " · чистовая" : " · ось"}') : '$name · $target',
        baseRect: !cornerDimensions && (showMountingDimensions ||
            (detailedMountingDimensions && point.id == selectedPointId)) && valid
            ? place(detailedMountingDimensions ? a + shift : center + const Offset(0, 66), detailedMountingDimensions ? (d.preview ? 106 : 140) : 190) : Rect.zero));
    }
    return result;
  }

  // Match the ceiling light callout. Hit areas may be larger than the visible pill.
  void _dimensionText(Canvas canvas, String text, Offset center,
      [Color color = const Color(0xFFFFD1A0)]) {
    final tp = TextPainter(text: TextSpan(text: text, style: TextStyle(
      color: color, fontSize: 11, fontWeight: FontWeight.w700)),
      textDirection: TextDirection.ltr, maxLines: 1)..layout();
    final rect = Rect.fromCenter(center: center, width: tp.width + 10, height: tp.height + 6);
    canvas.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(5)),
        Paint()..color = const Color(0xF0222428));
    tp.paint(canvas, center - Offset(tp.width/2,tp.height/2));
    tp.dispose();
  }

  void _drawDimensions(Canvas canvas, Size size) {
    for (final d in dimensionLayouts(size)) {
      final color = d.preview ? const Color(0xFFD8CCB4) : d.valid ? const Color(0xFFFFC28C) : const Color(0xFFFF967C);
      final stroke = Paint()..color = color..strokeWidth = 1.3;
      if (cornerDimensions) {
        if (d.valid) {
          final direct=Paint()..color=const Color(0xFFFFD1A0)..strokeWidth=1.3;
          canvas.drawLine(d.a,d.lineA,direct);
          canvas.drawLine(d.b,d.lineB,direct);
          canvas.drawLine(d.lineA,d.lineB,direct);
          canvas.drawCircle(d.a,2.4,direct);
          canvas.drawCircle(d.b,2.4,direct);
          final markerPoint = floor.electricalPoints.where((p)=>p.id==d.pointId).firstOrNull;
          if(markerPoint!=null) canvas.drawLine(d.b,marker(markerPoint),direct);
        }
        for (final label in [(d.distanceRect,d.distanceText),(d.heightRect,d.heightText)]) {
          if (label.$1 == Rect.zero) continue;
          _dimensionText(canvas, label.$2, label.$1.center, d.valid ? const Color(0xFFFFD1A0) : color);
        }
        continue;
      }
      if (d.valid) {
        canvas.drawLine(d.a, d.lineA, stroke);
        canvas.drawLine(d.b, d.lineB, stroke);
        canvas.drawLine(d.lineA, d.lineB, stroke);
        for (final at in [d.lineA, d.lineB]) {
          canvas.drawLine(at + const Offset(-3, 4), at + const Offset(3, -4), stroke);
        }
        canvas.drawCircle(d.b, 3, Paint()..color = color);
        if (detailedMountingDimensions) {
          canvas.drawCircle(d.a, 4, Paint()..color = color..style = PaintingStyle.stroke..strokeWidth = 1.5);
          final leader = Paint()..color = color.withValues(alpha: .65)..strokeWidth = 1;
          if (d.baseRect != Rect.zero) canvas.drawLine(d.a, d.baseRect.center, leader);
          if ((d.pointCenter - d.b).distance > 1) canvas.drawLine(d.pointCenter, d.b, leader);
        }
        if (d.distanceRect != Rect.zero) {
          final mid = (d.lineA + d.lineB) / 2;
          if ((d.distanceRect.center - mid).distance > 30) {
            canvas.drawLine(mid, d.distanceRect.center, stroke..color = color.withValues(alpha: .5));
          }
        }
      }
      if (detailedMountingDimensions && !d.valid && d.distanceRect != Rect.zero) {
        canvas.drawLine(d.pointCenter, d.distanceRect.center,
          Paint()..color = color.withValues(alpha: .6)..strokeWidth = 1);
      }
      if (detailedMountingDimensions && d.heightRect != Rect.zero) {
        canvas.drawLine(d.pointCenter, d.heightRect.center,
            Paint()..color = color.withValues(alpha: .55)..strokeWidth = 1);
      }
      for (final label in [(d.distanceRect, d.distanceText),
          (d.heightRect, d.heightText), (d.baseRect, d.baseText)]) {
        if (label.$1 == Rect.zero) continue;
        final rr = RRect.fromRectAndRadius(label.$1, const Radius.circular(7));
        canvas.drawRRect(rr, Paint()..color = const Color(0xF0222428));
        canvas.drawRRect(rr, Paint()..color = color.withValues(alpha: .5)
          ..style = PaintingStyle.stroke..strokeWidth = .7);
        final tp = TextPainter(text: TextSpan(text: label.$2,
          style: TextStyle(fontFamily: 'Roboto', color: color, fontSize: 12, fontWeight: FontWeight.w600)),
          textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')
          ..layout(maxWidth: label.$1.width - 12);
        tp.paint(canvas, label.$1.center - Offset(tp.width / 2, tp.height / 2));
      }
    }
  }

  void _cableDimensions(Canvas canvas,Size size){
    final net=floor.electricalNetwork;
    if(net==null)return;
    final cable=net.cables.where((c)=>c.id==measureCableId).firstOrNull;
    final path=net.routes3d.where((r)=>r.id==cable?.route3dId).firstOrNull;
    if(cable==null||path==null)return;
    try{ ElectricalRouteService.measureCable(floor,cable); }on FormatException{ return; }
    final taken=<Rect>[if(reservedRect!=null)reservedRect!,
      for(final point in floor.electricalPoints) Rect.fromCenter(center:marker(point),width:38,height:38)];
    void tag(Offset at,String value,Color color){
      for(final shift in const [Offset(0,-16),Offset(0,16),Offset(62,0),Offset(-62,0),Offset(0,39),Offset(0,-39)]){
        final center=at+shift;
        final box=Rect.fromCenter(center:center,width:math.max(76.0,value.length*7.5+12),height:24);
        if(box.left<2||box.right>size.width-2||box.top<1||box.bottom>size.height-1||taken.any(box.overlaps))continue;
        taken.add(box);
        canvas.drawLine(at,center,Paint()..color=color..strokeWidth=1);
        _dimensionText(canvas,value,center,color);
        break;
      }
    }
    const cyan=Color(0xff94d8ff),gold=Color(0xffffd295);
    for(var i=1;i<path.vertices.length;i++){
      final a=path.vertices[i-1],b=path.vertices[i];
      final mid=(p(a.xMm,a.yMm)+p(b.xMm,b.yMm))/2;
      tag(mid,CableTrace.leg(a,b),gold);
      final face=CableTrace.wallFace(floor,a,b);
      if(face==null)continue;
      final edge=p(face.x,face.y);
      final pen=Paint()..color=cyan..strokeWidth=1.2;
      canvas.drawLine(mid,edge,pen);
      canvas.drawCircle(edge,2.4,pen);
      tag((mid+edge)/2,'Стена ${((mid-edge).distance/scale).round()} мм',cyan);
    }
  }

  void _drawPhysicalRoutes(Canvas canvas, Size size) {
    final network = floor.electricalNetwork;
    if (network == null) return;
    final weak=network.circuits.where((c)=>c.kind==ElectricalCircuitKind.lowVoltage).map((c)=>c.id).toSet();
    final routes = {for (final r in network.routes3d) r.id: r};
    final drawn = <String>{};
    final tags=<Rect>[if(cableTags)for(final p in floor.electricalPoints)
      Rect.fromCenter(center:marker(p),width:42,height:42)];
    const colors = <Color>[
      Color(0xFFF2AA88), Color(0xFF75BCEF), Color(0xFF9CD5C7),
      Color(0xFFC7A8EA), Color(0xFFE4C77A), Color(0xFFABCC87),
    ];
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    bool picked(String id)=>id==focusCableId || id==measureCableId;
    for (final cable in [
      ...network.cables.where((c)=>!picked(c.id)&&!litCircuits.contains(c.circuitId)),
      ...network.cables.where((c)=>!picked(c.id)&&litCircuits.contains(c.circuitId)),
      ...network.cables.where((c)=>picked(c.id)),
    ]) {
      final signal=weak.contains(cable.circuitId);
      if(signalOnly!=null && signalOnly!=signal)continue;
      if (circuitFilterId != null && cable.circuitId != circuitFilterId) {
        continue;
      }
      final routeId = cable.route3dId;
      if (routeId == null) continue;
      final route = routes[routeId];
      if (route == null) continue;
      try {
        ElectricalRouteService.measureCable(floor, cable);
      } on FormatException {
        // Invalid, stale or unverified geometry must not masquerade as a valid
        // physical route on the installation plan.
        continue;
      }
      final dedup = routeId + '/' + cable.circuitId;
      if (!drawn.add(dedup)) continue;
      var hash = 0;
      for (final code in cable.circuitId.codeUnits) {
        hash = (hash * 31 + code) & 0x7fffffff;
      }
      final hit=litCircuits.contains(cable.circuitId);
      final strong=picked(cable.id) || (focusCableId==null && (hit||litCircuits.isEmpty));
      final color=(picked(cable.id)?const Color(0xffffed97):hit?const Color(0xffffae56):
        signal?(cable.cableSpec=='RG-6 75 Ом'?const Color(0xffc7a2ff):const Color(0xff39f9dd)):
        colors[hash % colors.length]).withValues(alpha:strong?1:.18);
      final outline = Paint()..color = const Color(0xFF211D1A).withValues(alpha: strong ? .8 : .18)
        ..strokeWidth = 5..strokeCap = StrokeCap.round;
      final stroke = Paint()
        ..color = color
        ..strokeWidth = picked(cable.id)?4.5:hit?3.7:2.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;
      final dot = Paint()..color = color;
      final points = route.vertices;
      final progress=reveal?.value??1.0;
      if(cableTags && progress>=1 && (measureCableId==null||cable.id==measureCableId)){
        final legs=<Offset>[];
        for(var j=1;j<points.length;j++){
          final a=p(points[j-1].xMm,points[j-1].yMm),b=p(points[j].xMm,points[j].yMm);
          if((a-b).distance>8)legs.add((a+b)/2);
        }
        final label='К${network.cables.indexOf(cable)+1}';
        for(final mid in legs){
          final pos=[for(final shift in const [Offset(0,-14),Offset(0,14),Offset(26,0),Offset(-26,0)])mid+shift]
            .where((m){
              final rect=Rect.fromCenter(center:m,width:48,height:24);
              return rect.left>0&&rect.top>0&&rect.right<size.width&&rect.bottom<size.height&&!tags.any(rect.overlaps);
            }).firstOrNull;
          if(pos==null)continue;
          tags.add(Rect.fromCenter(center:pos,width:48,height:24));
          canvas.drawLine(mid,pos,Paint()..color=color);
          _dimensionText(canvas,label,pos,color);
          break;
        }
      }
      for (var index = 1; index < points.length; index++) {
        final a = points[index - 1], b = points[index];
        final pa = p(a.xMm, a.yMm);
        final part=(progress*(points.length-1)-(index-1)).clamp(0.0,1.0).toDouble();
        if(part<=0)break;
        final pb=Offset.lerp(pa,p(b.xMm,b.yMm),part)!;
        if ((pa - pb).distance <= .01) {
          // Concentric circle: strictly vertical cable leg in XY projection.
          canvas.drawCircle(pb, 6, stroke);
          canvas.drawCircle(pb, 2.1, dot);
        } else {
          canvas.drawLine(pa, pb, outline);
          canvas.drawLine(pa, pb, stroke);
          if (index < points.length - 1) canvas.drawCircle(pb, 2.4, dot);
        }
      }
    }
    canvas.restore();
  }

  void _drawCrossings(Canvas canvas, Size size) {
    final report = ElectricalCrossingService.inspect(
      floor, circuitId: circuitFilterId,
    );
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    // Avoid overprinting shared cable routes with indistinguishable markers.
    final plotted = <String>{};
    for (final notice in report.notices) {
      final key = notice.wallId + '/' + notice.kind.name + '/' +
          notice.xMm.toStringAsFixed(1) + '/' +
          notice.yMm.toStringAsFixed(1);
      if (!plotted.add(key)) continue;
      if (notice.kind == ElectricalCrossingKind.unsupportedWall) continue;
      final at = p(notice.xMm, notice.yMm);
      const warning = Color(0xFFFFA578);
      const info = Color(0xFF8BD7BC);
      final color = notice.needsReview ? warning : info;
      final outer = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5;
      canvas.drawCircle(at, 8.5, Paint()
        ..color = darkMode ? const Color(0xFF18222C) : Colors.white);
      canvas.drawCircle(at, 8.5, outer);
      final tp = TextPainter(
        text: TextSpan(
          text: notice.needsReview ? '!' : 'i',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: color, fontSize: 10,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
    }
    canvas.restore();
  }

  void _symbol(Canvas canvas, Offset c, ElectricalPoint point, bool selected,
      {double angle = 0, bool muted = false}) {
    // Preserve the six approved symbol shapes and their role colours.
    // Selection changes the stroke weight, not the semantic colour.
    final iconColor = switch (point.type) {
      ElectricalPointType.socket || ElectricalPointType.frame =>
        const Color(0xFF0760FD),
      ElectricalPointType.switchPoint => const Color(0xFF00BB6D),
      ElectricalPointType.ceilingLight || ElectricalPointType.wallLight =>
        muted ? const Color(0xFF9A9DA4) : const Color(0xFFFF9E0D),
      ElectricalPointType.tvSocket => const Color(0xFF7030FC),
      ElectricalPointType.dataSocket => const Color(0xFF02BED1),
      ElectricalPointType.panel => const Color(0xFFFF3435),
      ElectricalPointType.junctionBox => const Color(0xFFB8BCC4),
      ElectricalPointType.appliance => const Color(0xFFDDB58C),
    };
    final stroke = Paint()..color = iconColor
      ..strokeWidth = selected ? 2.8 : 2
      ..style = PaintingStyle.stroke;
    final fill = Paint()..color = darkMode
        ? const Color(0xFF202631) : const Color(0xFFFDFDFD);
    final type = point.type;

    if (faceMarkers && point.modules.isNotEmpty &&
        (type == ElectricalPointType.frame || point.modules.length > 1)) {
      _unifiedFrame(canvas,c,point,selected,angle);
      return;
    }
    if (type == ElectricalPointType.frame || point.modules.length > 1) {
      final count = point.modules.length.clamp(1, 5).toInt();
      // Keep symbols legible when zoomed out, but honour real CAD pitch
      // as soon as the scale supports it. Exact millimetres live in the model.
      final moduleStep = (point.modulePitchMm * scale)
          .clamp(12.0, 36.0).toDouble();
      final vertical = point.frameVertical;
      // Vertically stacked devices share the SAME U in plan and differ in Z.
      // Do not fake a floor-plane footprint extending through the wall.
      final visibleCount = vertical ? 1 : count;
      final rect = Rect.fromCenter(
        center: Offset.zero,
        width: visibleCount * moduleStep + 6,
        height: 18,
      );
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(angle);
      final housing = RRect.fromRectAndRadius(
        rect, const Radius.circular(5));
      canvas.drawRRect(housing, Paint()..color = darkMode ? const Color(0xFF202631) : const Color(0xFFF9F9F5));
      canvas.drawRRect(housing, stroke);
      if (selected) canvas.drawRRect(RRect.fromRectAndRadius(rect.inflate(3), const Radius.circular(7)),
        Paint()..color = const Color(0xFFFFC28C)..style = PaintingStyle.stroke..strokeWidth = 2);
      for (var i = 1; i < visibleCount; i++) {
        final x = rect.left + 3 + moduleStep * i;
        canvas.drawLine(Offset(x, rect.top + 2),
            Offset(x, rect.bottom - 2), stroke);
      }
      for (var i = 0; i < visibleCount; i++) {
        final module = point.modules[i];
        final mc = Offset(rect.left + 3 + moduleStep * (i + .5), 0);
        switch (module) {
          case ElectricalModuleType.socket220:
            _socket(canvas, mc, stroke);
            break;
          case ElectricalModuleType.switch1:
            canvas.drawLine(mc + const Offset(-3, 3),
                mc + const Offset(4, -4), stroke);
            break;
          case ElectricalModuleType.switch2:
            _text(canvas, 'S2', mc, 6.5);
            break;
          case ElectricalModuleType.tv:
            _text(canvas, 'TV', mc, 6.2);
            break;
          case ElectricalModuleType.data:
            _text(canvas, 'RJ', mc, 6.2);
            break;
          case ElectricalModuleType.blank:
            canvas.drawCircle(mc, 1.2, stroke);
            break;
        }
      }
      if (vertical) _text(canvas, '×$count',
          Offset(rect.right + 13, rect.top + 2), 9);
      canvas.restore();
      return;
    }

    final image = iconAssets?.images[electricIconKind(type)];
    if (image != null) {
      if (selected) canvas.drawRRect(RRect.fromRectAndRadius(
        Rect.fromCenter(center: c, width: 34, height: 34), const Radius.circular(10)),
        Paint()..color = const Color(0xFFFFC28C)..style = PaintingStyle.stroke..strokeWidth = 2);
      final brush = Paint()..filterQuality = FilterQuality.high;
      if (muted) {
        brush.colorFilter = const ColorFilter.matrix(<double>[
          .13,.43,.04,0,0, .13,.43,.04,0,0, .13,.43,.04,0,0, 0,0,0,1,0,
        ]);
      }
      canvas.drawImageRect(image, Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromCenter(center: c, width: 28, height: 28), brush);
      return;
    }
    final radius = 7.0;
    canvas.drawCircle(c, selected ? radius + 2 : radius, fill);
    canvas.drawCircle(c, selected ? radius + 2 : radius, stroke);
    switch (type) {
      case ElectricalPointType.panel:
        canvas.drawRect(Rect.fromCenter(center: c, width: 12, height: 16), stroke);
        canvas.drawLine(c + const Offset(-3, -3), c + const Offset(3, -3), stroke);
        canvas.drawLine(c + const Offset(-3, 2), c + const Offset(3, 2), stroke);
        break;
      case ElectricalPointType.junctionBox:
        canvas.drawRect(Rect.fromCenter(center: c, width: 12, height: 12), stroke);
        canvas.drawLine(c + const Offset(-4, -4), c + const Offset(4, 4), stroke);
        canvas.drawLine(c + const Offset(4, -4), c + const Offset(-4, 4), stroke);
        break;
      case ElectricalPointType.ceilingLight:
        canvas.drawLine(c + const Offset(-5, 0), c + const Offset(5, 0), stroke);
        canvas.drawLine(c + const Offset(0, -5), c + const Offset(0, 5), stroke);
        break;
      case ElectricalPointType.wallLight:
        canvas.drawArc(Rect.fromCircle(center: c, radius: 5), -math.pi / 2, math.pi, false, stroke);
        break;
      case ElectricalPointType.switchPoint:
        canvas.drawLine(c + const Offset(-3, 3), c + const Offset(4, -4), stroke);
        break;
      case ElectricalPointType.socket:
        _socket(canvas, c, stroke);
        break;
      case ElectricalPointType.tvSocket:
        _text(canvas, 'TV', c, 7.5);
        break;
      case ElectricalPointType.dataSocket:
        _text(canvas, 'RJ', c, 7.2);
        break;
      case ElectricalPointType.frame:
        break;
      case ElectricalPointType.appliance:
        canvas.drawLine(c + const Offset(-4, -4), c + const Offset(4, 4), stroke);
        break;
    }
  }

  void _unifiedFrame(Canvas canvas,Offset center,ElectricalPoint point,bool selected,double angle) {
    final count=point.modules.length.clamp(1,5).toInt();
    final step=(point.modulePitchMm*scale).clamp(24.0,36.0).toDouble();
    final visibleCount=point.frameVertical?1:count;
    final rect=Rect.fromCenter(center:Offset.zero,width:step*visibleCount+6,height:30);
    final housing=RRect.fromRectAndRadius(rect,const Radius.circular(7));
    canvas.save();
    canvas.translate(center.dx,center.dy);
    canvas.rotate(angle);
    canvas.drawRRect(housing,Paint()..color=const Color(0xF22A2D33));
    canvas.drawRRect(housing,Paint()..color=selected?const Color(0xFFFFC28C):const Color(0xFFB8B4AF)
      ..style=PaintingStyle.stroke..strokeWidth=selected?1.8:1.0);
    for(var i=0;i<visibleCount;i++){
      final module=point.modules[i];
      final pos=Offset(rect.left+3+(i+.5)*step,0);
      if(i>0){
        final x=rect.left+3+i*step;
        canvas.drawLine(Offset(x,-10),Offset(x,10),Paint()..color=const Color(0x55D4D0CA)..strokeWidth=.7);
      }
      final kind=electricModuleIconKind(module);
      final image=kind==null?null:iconAssets?.images[kind];
      canvas.save();
      canvas.translate(pos.dx,pos.dy);
      canvas.rotate(-angle);
      if(image!=null){
        canvas.drawImageRect(image,Rect.fromLTWH(0,0,image.width.toDouble(),image.height.toDouble()),
          Rect.fromCenter(center:Offset.zero,width:22,height:22),Paint()..filterQuality=FilterQuality.high);
      }else if(kind!=null){
        // The editor can paint before PNG decoding finishes.
        final stroke=Paint()..color=const Color(0xFFF4EDE5)..strokeWidth=1.4..style=PaintingStyle.stroke;
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center:Offset.zero,width:18,height:18),const Radius.circular(4)),stroke);
        if(module==ElectricalModuleType.socket220){_socket(canvas,Offset.zero,stroke);}
        else if(module==ElectricalModuleType.tv || module==ElectricalModuleType.data){
          _text(canvas,module==ElectricalModuleType.tv?'TV':'RJ',Offset.zero,7);
        }else{canvas.drawLine(const Offset(-3,3),const Offset(4,-4),stroke);}
      }else{
        canvas.drawCircle(Offset.zero,2,Paint()..color=const Color(0xFFAAA9A8));
      }
      if(module==ElectricalModuleType.switch2){
        final tp=TextPainter(text:const TextSpan(text:'2',style:TextStyle(color:Colors.white,fontSize:8,fontWeight:FontWeight.w700)),textDirection:TextDirection.ltr)..layout();
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(5,-11,tp.width+3,tp.height+1),const Radius.circular(3)),Paint()..color=const Color(0xFF202631));
        tp.paint(canvas,const Offset(6,-11));
      }
      canvas.restore();
    }
    if(point.frameVertical&&count>1){
      final tp=TextPainter(text:TextSpan(text:'×$count',style:const TextStyle(color:Color(0xFFF4EDE5),fontSize:10,fontWeight:FontWeight.w700)),textDirection:TextDirection.ltr)..layout();
      tp.paint(canvas,Offset(rect.right+3,-tp.height/2));
    }
    canvas.restore();
  }

  void _socket(Canvas canvas, Offset c, Paint stroke) {
    canvas.drawCircle(c + const Offset(-2.5, 0), 1.2, stroke);
    canvas.drawCircle(c + const Offset(2.5, 0), 1.2, stroke);
  }

  void _text(Canvas canvas, String text, Offset c, double size) {
    final tp = TextPainter(
      text: TextSpan(text: text, style: TextStyle(color: const Color(0xFF9B4327), fontSize: size, fontWeight: FontWeight.w800)),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant ElectricalPlanPainter oldDelegate) => true;
}


class ElectricalDimensionLayout {
  const ElectricalDimensionLayout({required this.pointId, required this.a,
    required this.b, required this.lineA, required this.lineB, required this.valid,
    required this.distanceText, required this.distanceRect, required this.heightText,
    required this.heightRect, required this.baseText, required this.baseRect,
    this.pointCenter = Offset.zero, this.preview = false});
  final String pointId, distanceText, heightText, baseText;
  final Offset a, b, lineA, lineB, pointCenter;
  final bool preview;
  final Rect distanceRect, heightRect, baseRect;
  final bool valid;
}

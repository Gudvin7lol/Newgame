import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../widgets/elevation_scale.dart';

import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import '../services/geometry_service.dart';
import '../services/equipment_placement_service.dart';
import '../services/material_catalog.dart';
import '../services/object_catalog.dart';

class ElevationPainter extends CustomPainter {
  ElevationPainter({
    required this.floor,
    required this.face,
    required this.run,
    required this.heightMm,
    required this.settings,
    this.drawMaterialFill = true,
    this.drawBackground = true,
    this.projection = false,
    this.dimensionProgress = 1,
    this.badge = true,
  });

  final FloorPlan floor;
  final RoomFace face;
  final ElevationRun run;
  final double heightMm;
  final RoomMaterialSettings settings;
  final bool drawMaterialFill;
  final bool drawBackground;
  final bool projection, badge;
  final double dimensionProgress;

  @override
  void paint(Canvas canvas, Size size) {
    if (drawBackground) {
      canvas.drawRect(Offset.zero & size, Paint()..color = ZamerColors.background);
    }
    final runLen = run.lengthMm;
    if (runLen <= 0) return;

    // On a narrow phone the inline canvas used to be barely taller than
    // twice the old 52 px margin, shrinking a 2.7 m wall to a tiny square.
    final scale = elevationScale(size, runLen, heightMm);
    final drawW = runLen * scale;
    final drawH = heightMm * scale;
    final left = (size.width - drawW) / 2;
    final top = (size.height - drawH) / 2;
    final rect = Rect.fromLTWH(left, top, drawW, drawH);

    final wallFinish = MaterialCatalog.byId(
      settings.wallTileEnabledFor(run.id)
          ? settings.wallTileMaterialId
          : settings.wallMaterialId,
    );
    if (drawMaterialFill) {
      _drawWallFinish(canvas, rect, scale, wallFinish);
    }
    if (!projection && settings.wallTileEnabledFor(run.id)) {
      _drawWallTiles(canvas, rect, scale, fillSurface: drawMaterialFill);
    }
    canvas.drawRect(
      rect,
      Paint()
        ..color = ZamerColors.textSecondary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6,
    );

    final openingSpans = <_ElevationOpeningSpan>[];
    var accumulated = 0.0;
    for (final edge in run.edges) {
      final wall = floor.wallById(edge.wallId);
      if (wall == null) continue;
      final segmentLen = GeometryService.wallFaceLengthMm(face, edge);
      for (final opening in wall.openings) {
        final faceOffset = GeometryService.openingOffsetFromFaceStart(
          floor,
          face,
          edge,
          opening,
        );
        final totalOffset = accumulated + faceOffset;
        openingSpans.add(
          _ElevationOpeningSpan(
            startMm: totalOffset,
            endMm: totalOffset + opening.widthMm,
            type: opening.type,
          ),
        );
        if (projection) continue;
        final x = left + totalOffset * scale;
        final w = opening.widthMm * scale;
        final yBottom = rect.bottom - opening.sillHeightMm * scale;
        final h = opening.heightMm * scale;
        final oRect = Rect.fromLTWH(x, yBottom - h, w, h);
        final window=opening.type==OpeningType.window;
        final rise=opening.archRise*scale;
        final shape=Path();
        if(rise>0){
          shape.moveTo(oRect.left,oRect.bottom);
          shape.lineTo(oRect.left,oRect.top+rise);
          shape.arcTo(Rect.fromLTWH(x,oRect.top,w,2*rise),math.pi,math.pi,false);
          shape.lineTo(oRect.right,oRect.bottom);
          shape.close();
        }else{shape.addRect(oRect);}
        final ink=window?ZamerColors.info:ZamerColors.accent;
        canvas.drawPath(shape,Paint()..color=ink.withValues(alpha:.18));
        final pen=Paint()..color=ink.withValues(alpha:.84)..style=PaintingStyle.stroke..strokeWidth=1.4;
        canvas.drawPath(shape,pen);
        final count=window?opening.sashCount:opening.construction==DoorConstruction.pair?2:1;
        for(int i=1;i<count;i++){
          final dx=x+w*i/count;
          canvas.drawLine(Offset(dx,oRect.top),Offset(dx,oRect.bottom),pen);
        }
        _label(
          canvas,
          opening.type == OpeningType.window
              ? 'Окно\n${opening.widthMm.round()}×${opening.heightMm.round()}'
              : '${rise>0?"Арка":opening.construction==DoorConstruction.passage?"Проём":"Дверь"}\n${opening.widthMm.round()}×${opening.heightMm.round()}',
          oRect.center,
          11,
        );
      }
      _drawElectricalForEdge(
        canvas,
        rect,
        scale,
        accumulated,
        edge,
        wall,
        segmentLen,
      );
      if (!projection) _drawMountedObjectsForEdge(canvas, rect, scale, accumulated, edge, wall);
      accumulated += segmentLen;
    }

    if (!projection && badge) _materialBadge(
      canvas,
      rect.topLeft + const Offset(8, 8),
      wallFinish.name,
      wallFinish.color,
    );
    if (dimensionProgress <= 0) return;
    canvas.save();
    if (dimensionProgress < 1) {
      final x = size.width * (dimensionProgress * 1.65).clamp(0, 1);
      final y = size.height * ((dimensionProgress - .16) * 1.75).clamp(0, 1);
      final lower = size.width * ((dimensionProgress - .4) * 1.67).clamp(0, 1);
      canvas.clipPath(Path()
        ..addRect(Rect.fromLTWH(0, 0, x, top))
        ..addRect(Rect.fromLTWH(0, top, left, y))
        ..addRect(Rect.fromLTWH(left, rect.bottom, lower, size.height - rect.bottom)));
    }
    _drawDimensionChain(canvas, rect, scale, openingSpans, runLen);

    _dimensionLine(
      canvas,
      Offset(left, top - 22),
      Offset(rect.right, top - 22),
      '${runLen.round()} мм${run.isCurved ? ' по дуге' : ''}',
    );
    _dimensionLine(
      canvas,
      Offset(left - 28, top),
      Offset(left - 28, rect.bottom),
      '${heightMm.round()} мм',
      vertical: true,
    );
    canvas.restore();
  }

  void _drawWallFinish(
    Canvas canvas,
    Rect rect,
    double scale,
    VisualMaterialPreset preset,
  ) {
    final base = Color.lerp(
      ZamerColors.surfaceHigh,
      preset.color,
      preset.textureAsset == null ? .58 : .78,
    )!;
    canvas.drawRect(rect, Paint()..color = base);
    canvas.save();
    canvas.clipRect(rect);

    final line = Paint()
      ..color = Color.lerp(base, const Color(0xFF263238), .42)!
          .withValues(alpha: .34)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .75;

    if (preset.pattern == 'brick') {
      final course = math.max(5.0, 75 * scale);
      final brick = math.max(12.0, 250 * scale);
      var row = 0;
      for (double y = rect.top; y <= rect.bottom + course; y += course) {
        canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), line);
        final shift = row.isOdd ? brick / 2 : 0.0;
        for (
          double x = rect.left - brick + shift;
          x <= rect.right + brick;
          x += brick
        ) {
          canvas.drawLine(
            Offset(x, y),
            Offset(x, math.min(rect.bottom, y + course)),
            line,
          );
        }
        row++;
      }
    } else if (preset.pattern == 'concrete') {
      final dot = Paint()
        ..color = const Color(0xFF243038).withValues(alpha: .16);
      const columns = 18;
      const rows = 12;
      for (var row = 0; row < rows; row++) {
        for (var col = 0; col < columns; col++) {
          final seed = row * 37 + col * 53;
          final dx = ((seed * 17) % 83) / 83.0;
          final dy = ((seed * 29) % 79) / 79.0;
          canvas.drawCircle(
            Offset(
              rect.left + (col + dx) / columns * rect.width,
              rect.top + (row + dy) / rows * rect.height,
            ),
            .55 + (seed % 3) * .22,
            dot,
          );
        }
      }
    } else if (preset.pattern == 'wood') {
      final spacing = math.max(6.0, 193 * scale);
      for (double y = rect.top; y < rect.bottom; y += spacing) {
        canvas.drawLine(Offset(rect.left, y), Offset(rect.right, y), line);
      }
    }
    canvas.restore();
  }

  void _drawWallTiles(
    Canvas canvas,
    Rect rect,
    double scale, {
    required bool fillSurface,
  }) {
    final from = settings.wallTileFromMm.clamp(0, heightMm).toDouble();
    final to = settings.wallTileToMm.clamp(from, heightMm).toDouble();
    if (to <= from) return;
    final topY = rect.bottom - to * scale;
    final bottomY = rect.bottom - from * scale;
    final tileRect = Rect.fromLTRB(rect.left, topY, rect.right, bottomY);
    canvas.save();
    canvas.clipRect(tileRect);
    if (fillSurface) {
      canvas.drawRect(tileRect, Paint()..color = ZamerColors.surfaceHighest);
    }
    if (settings.wallTileMirroredFor(run.id)) {
      canvas.translate(tileRect.left + tileRect.right, 0);
      canvas.scale(-1, 1);
    }
    final tileWidthMm = settings.wallTileWidthFor(run.id);
    final tileHeightMm = settings.wallTileHeightFor(run.id);
    final tw = math.max(1.0, tileWidthMm * scale);
    final th = math.max(1.0, tileHeightMm * scale);
    final offX = (settings.wallTileXFor(run.id) % tileWidthMm) * scale;
    final offY = (settings.wallTileYFor(run.id) % tileHeightMm) * scale;
    final stroke = Paint()
      ..color = ZamerColors.textFaint.withValues(alpha: .85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(0.8, settings.wallTileGroutMm * scale);
    var row = 0;
    for (
      double y = tileRect.top - th + offY;
      y < tileRect.bottom + th;
      y += th
    ) {
      final rowOffset = settings.wallTilePattern == 'half' && row.isOdd
          ? tw / 2
          : 0.0;
      for (
        double x = tileRect.left - tw + offX + rowOffset;
        x < tileRect.right + tw;
        x += tw
      ) {
        canvas.drawRect(Rect.fromLTWH(x, y, tw, th), stroke);
      }
      row++;
    }
    canvas.restore();
    canvas.drawRect(
      tileRect,
      Paint()
        ..color = ZamerColors.textMuted
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  void _drawDimensionChain(
    Canvas canvas,
    Rect rect,
    double scale,
    List<_ElevationOpeningSpan> spans,
    double runLengthMm,
  ) {
    final sorted = [...spans]..sort((a, b) => a.startMm.compareTo(b.startMm));
    var cursor = 0.0;
    final y = rect.bottom + 18;
    for (final span in sorted) {
      final start = span.startMm.clamp(cursor, runLengthMm).toDouble();
      final end = span.endMm.clamp(start, runLengthMm).toDouble();
      if (start - cursor > 1) {
        _dimensionChainSegment(
          canvas,
          rect.left + cursor * scale,
          rect.left + start * scale,
          y,
          '${(start - cursor).round()}',
          false,
        );
      }
      if (end - start > 1) {
        _dimensionChainSegment(
          canvas,
          rect.left + start * scale,
          rect.left + end * scale,
          y,
          '${span.type == OpeningType.window ? 'О' : 'Д'} ${(end - start).round()}',
          true,
        );
      }
      cursor = math.max(cursor, end);
    }
    if (runLengthMm - cursor > 1) {
      _dimensionChainSegment(
        canvas,
        rect.left + cursor * scale,
        rect.right,
        y,
        '${(runLengthMm - cursor).round()}',
        false,
      );
    }
  }

  void _dimensionChainSegment(
    Canvas canvas,
    double x1,
    double x2,
    double y,
    String text,
    bool opening,
  ) {
    final p = Paint()
      ..color = opening ? ZamerColors.success : ZamerColors.textMuted
      ..strokeWidth = 1;
    canvas.drawLine(Offset(x1, y), Offset(x2, y), p);
    canvas.drawLine(Offset(x1, y - 4), Offset(x1, y + 4), p);
    canvas.drawLine(Offset(x2, y - 4), Offset(x2, y + 4), p);
    _dimensionText(canvas, text, Offset((x1 + x2) / 2, y - 7));
  }

  void _materialBadge(Canvas canvas, Offset origin, String text, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: ZamerColors.textPrimary,
          fontSize: 9,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 150);
    final rect = Rect.fromLTWH(
      origin.dx,
      origin.dy,
      tp.width + 28,
      tp.height + 10,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(7)),
      Paint()..color = ZamerColors.surfaceLow.withValues(alpha: .94),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(7)),
      Paint()
        ..color = ZamerColors.outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = .8,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(origin.dx + 6, origin.dy + 6, 10, 10),
        const Radius.circular(3),
      ),
      Paint()..color = color,
    );
    tp.paint(canvas, Offset(origin.dx + 21, origin.dy + 5));
  }

  void _drawMountedObjectsForEdge(
    Canvas canvas,
    Rect rect,
    double scale,
    double accumulated,
    FaceEdge edge,
    PlanWall wall,
  ) {
    final a = floor.nodeById(wall.startNodeId);
    final b = floor.nodeById(wall.endNodeId);
    if (a == null || b == null) return;
    final dx = b.xMm - a.xMm, dy = b.yMm - a.yMm;
    final wallLength = math.sqrt(dx * dx + dy * dy);
    if (wallLength < 1) return;

    for (final object in floor.planObjects) {
      if (object.catalogId.isEmpty || object.layer == ProjectLayer.demolition) {
        continue;
      }
      final item = ObjectCatalog.byId(object.catalogId);
      if (item.mount != CatalogMount.wall) continue;
      final mount = EquipmentPlacementService.wallMountForObject(
        floor: floor, object: object,
      );
      final inside = edge.fromNodeId == wall.startNodeId ? 1 : -1;
      if (mount == null || mount.wallId != wall.id || mount.wallSide != inside) continue;
      var offset = inside == 1 ? mount.wallOffsetMm : wallLength - mount.wallOffsetMm;
      offset -= GeometryService.wallFaceStartShiftMm(floor, face, edge);
      final x = rect.left + (accumulated + offset) * scale;
      final w = math.max(8.0, object.widthMm * scale);
      final h = math.max(8.0, object.heightMm * scale);
      final y = rect.bottom - (object.elevationMm + object.heightMm) * scale;
      final objectRect = Rect.fromLTWH(x - w / 2, y, w, h);
      final isLight = object.type == PlanObjectType.lighting;
      canvas.drawRRect(
        RRect.fromRectAndRadius(objectRect, const Radius.circular(3)),
        Paint()
          ..color = isLight
              ? ZamerColors.warning.withValues(alpha: .45)
              : ZamerColors.textPrimary.withValues(alpha: .88),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(objectRect, const Radius.circular(3)),
        Paint()
          ..color = isLight ? ZamerColors.warning : ZamerColors.textMuted
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.1,
      );
      _label(
        canvas,
        object.label.isEmpty ? item.name : object.label,
        objectRect.center,
        8,
      );
      if (dimensionProgress > 0) _dimensionText(
        canvas,
        '${object.elevationMm.round()} мм',
        Offset(objectRect.right + 18, objectRect.bottom),
      );
    }
  }

  void _drawElectricalForEdge(
    Canvas canvas,
    Rect rect,
    double scale,
    double accumulated,
    FaceEdge edge,
    PlanWall wall,
    double segmentLen,
  ) {
    for (final point in floor.electricalPoints) {
      if (point.wallId != wall.id || !point.isWallDevice) continue;
      final insideSide = edge.fromNodeId == wall.startNodeId ? 1 : -1;
      if (point.wallSide != insideSide) continue;
      var offset = point.wallOffsetMm ?? 0;
      if (edge.fromNodeId != wall.startNodeId) {
        offset = floor.wallLengthMm(wall) - offset;
      }
      offset -= GeometryService.wallFaceStartShiftMm(floor, face, edge);
      final x = rect.left + (accumulated + offset) * scale;
      final y =
          rect.bottom - point.heightMm.clamp(0, heightMm).toDouble() * scale;
      _electricalSymbol(canvas, Offset(x, y), point);
      _dimensionText(canvas, '${point.heightMm.round()}', Offset(x + 18, y));
    }
  }

  void _electricalSymbol(Canvas canvas, Offset c, ElectricalPoint p) {
    final stroke = Paint()
      ..color = ZamerColors.warning
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final fill = Paint()..color = ZamerColors.surfaceHigh;
    if (p.type == ElectricalPointType.wallLight) {
      canvas.drawCircle(c, 7, fill);
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: 6),
        -math.pi / 2,
        math.pi,
        false,
        stroke,
      );
      return;
    }
    final count = math.max(1, p.modules.length);
    final w = math.max(18.0, count * 15.0);
    final r = Rect.fromCenter(center: c, width: w, height: 16);
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(3)),
      fill,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(r, const Radius.circular(3)),
      stroke,
    );
    final moduleW = w / count;
    for (var i = 1; i < count; i++) {
      final x = r.left + moduleW * i;
      canvas.drawLine(Offset(x, r.top), Offset(x, r.bottom), stroke);
    }
    for (var i = 0; i < count; i++) {
      final module = i < p.modules.length
          ? p.modules[i]
          : ElectricalModuleType.socket220;
      final text = switch (module) {
        ElectricalModuleType.socket220 => '○',
        ElectricalModuleType.switch1 => 'S',
        ElectricalModuleType.switch2 => 'S2',
        ElectricalModuleType.tv => 'TV',
        ElectricalModuleType.data => 'RJ',
        ElectricalModuleType.blank => '·',
      };
      final center = Offset(r.left + moduleW * (i + 0.5), c.dy);
      _label(canvas, text, center, text.length > 1 ? 7 : 10);
    }
  }

  void _dimensionLine(
    Canvas canvas,
    Offset a,
    Offset b,
    String text, {
    bool vertical = false,
  }) {
    final p = Paint()
      ..color = ZamerColors.textMuted
      ..strokeWidth = 1;
    canvas.drawLine(a, b, p);
    if (vertical) {
      canvas.drawLine(a + const Offset(-5, 0), a + const Offset(5, 0), p);
      canvas.drawLine(b + const Offset(-5, 0), b + const Offset(5, 0), p);
      _dimensionText(
        canvas,
        text,
        (a + b) / 2,
        rotate: true,
      );
    } else {
      canvas.drawLine(a + const Offset(0, -5), a + const Offset(0, 5), p);
      canvas.drawLine(b + const Offset(0, -5), b + const Offset(0, 5), p);
      _dimensionText(canvas, text, (a + b) / 2);
    }
  }

  void _dimensionText(
    Canvas canvas,
    String text,
    Offset center, {
    bool rotate = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: const TextStyle(
          color: ZamerColors.textPrimary,
          fontSize: 10,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.save();
    canvas.translate(center.dx, center.dy);
    if (rotate) canvas.rotate(-math.pi / 2);
    final badge = Rect.fromCenter(
      center: Offset.zero,
      width: tp.width + 8,
      height: tp.height + 5,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(badge, const Radius.circular(4)),
      Paint()..color = ZamerColors.surfaceLow.withValues(alpha: .94),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(badge, const Radius.circular(4)),
      Paint()
        ..color = ZamerColors.outlineSoft
        ..style = PaintingStyle.stroke
        ..strokeWidth = .7,
    );
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
  }

  void _label(Canvas canvas, String text, Offset center, double fontSize) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: ZamerColors.textPrimary,
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          height: 1.25,
        ),
      ),
      textAlign: TextAlign.center,
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: 130);
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant ElevationPainter oldDelegate) => true;
}

class _ElevationOpeningSpan {
  const _ElevationOpeningSpan({
    required this.startMm,
    required this.endMm,
    required this.type,
  });
  final double startMm;
  final double endMm;
  final OpeningType type;
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import '../services/geometry_service.dart';
import '../services/material_catalog.dart';
import '../services/layout_service.dart';

/// Highlights the active room on top of the measured CAD plan.
///
/// The base CAD painter already renders the actual floor finish from the same
/// RoomMaterialSettings used by 3D. This overlay only adds selection feedback,
/// material identity and installation direction so editing stays readable.
class FloorFinishPlanOverlayPainter extends CustomPainter {
  const FloorFinishPlanOverlayPainter({
    required this.floor,
    required this.mmToPx,
    required this.origin,
    this.selectedFaceKey,
    this.layoutStartMm,
    this.linking=false,this.underlay=false,
  });

  final FloorPlan floor;
  final double mmToPx;
  final Offset origin;
  final String? selectedFaceKey;
  final bool linking,underlay;
  final math.Point<double>? layoutStartMm;

  Offset _toCanvas(math.Point<double> p) =>
      origin + Offset(p.x * mmToPx, p.y * mmToPx);

  Path _roomPath(RoomFace face) {
    final path = Path();
    if (face.innerPolygon.isEmpty) return path;
    final first = _toCanvas(face.innerPolygon.first);
    path.moveTo(first.dx, first.dy);
    for (final point in face.innerPolygon.skip(1)) {
      final p = _toCanvas(point);
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    return path;
  }

  @override
  void paint(Canvas canvas, Size size) {
    RoomFace? selected;
    for (final face in GeometryService.roomFaces(floor)) {
      if(linking&&floor.carpetRoomIds.contains(floor.roomMetaByKey(face.key)?.id)){
        canvas.drawPath(_roomPath(face),Paint()..color=const Color(0x5050a492));
      }
      if (face.key == selectedFaceKey) {
        selected = face;
      }
    }
    if (selected == null) return;

    final meta = floor.roomMetaByKey(selected.key);
    if (meta == null) return;
    final settings = meta.materials;
    final path = _roomPath(selected);
    final bounds = path.getBounds();
    if (bounds.isEmpty) return;

    if(underlay){
      final sheet=settings.underlayMode=='sheet';
      final dx=(sheet?settings.underlaySheetWidthMm:settings.underlayRollWidthMm)*mmToPx;
      final dy=settings.underlaySheetHeightMm*mmToPx;
      final a=_toCanvas(LayoutService.floorPatternAnchor(floor,selected));
      canvas.save();canvas.clipPath(path);
      canvas.drawPath(path,Paint()..color=const Color(0xbde2efe6));
      canvas.translate(a.dx,a.dy);
      canvas.rotate(settings.floorDirectionDeg*math.pi/180);
      canvas.translate(settings.underlayOffsetXMm*mmToPx,settings.underlayOffsetYMm*mmToPx);
      final clip=canvas.getLocalClipBounds(),grid=Path();
      if(dx>=2&&(!sheet||dy>=2)){
        final start=sheet?(clip.top/dy).floor():0;
        final stop=sheet?(clip.bottom/dy).ceil():1;
        for(var r=start;r<stop;r++){
          final top=sheet?r*dy:clip.top,bottom=sheet?(r+1)*dy:clip.bottom;
          final phase=sheet&&r.isOdd?dx*.5:0.0;
          if(sheet){grid..moveTo(clip.left,top)..lineTo(clip.right,top);}
          for(var x=((clip.left-phase)/dx).floor()*dx+phase;x<clip.right;x+=dx){
            grid..moveTo(x,top)..lineTo(x,bottom);
          }
        }
        canvas.drawPath(grid,Paint()..style=PaintingStyle.stroke..strokeWidth=1..color=const Color(0xff4b8575));
      }
      canvas.drawCircle(Offset.zero,4,Paint()..color=const Color(0xff236257));
      canvas.restore();
    }
    final preset = MaterialCatalog.byId(settings.floorMaterialId);
    canvas.drawPath(
      path,
      Paint()..color = ZamerColors.accent.withValues(alpha: .055),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = ZamerColors.accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2,
    );

    // Show the point the installer actually touched, not a hard-coded
    // room-centre dot. Stored phase offsets are updated by the floor editor.
    if (layoutStartMm case final startMm?) {
      final marker = _toCanvas(startMm);
      canvas.drawCircle(marker, 11, Paint()
        ..color = ZamerColors.accent.withValues(alpha: .18));
      canvas.drawCircle(marker, 5.5, Paint()
        ..color = ZamerColors.accent);
      canvas.drawCircle(marker, 2.3, Paint()
        ..color = ZamerColors.background);
    }

    if(bounds.shortestSide<85||underlay||settings.floorMode=='none')return;
    final directionDeg = settings.floorTile || settings.floorMode == 'tile'
        ? LayoutService.tileDirection(settings)
        : settings.floorDirectionDeg;
    final angle = directionDeg * math.pi / 180;
    final center = bounds.center;
    final radius = math.min(42.0, bounds.shortestSide * .18);
    final direction = Offset(math.cos(angle), math.sin(angle));
    final start = center - direction * radius;
    final end = center + direction * radius;
    final guide = Paint()
      ..color = ZamerColors.accent
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(start, end, guide);

    final normal = Offset(-direction.dy, direction.dx);
    const arrow = 9.0;
    canvas.drawLine(
      end,
      end - direction * arrow + normal * arrow * .55,
      guide,
    );
    canvas.drawLine(
      end,
      end - direction * arrow - normal * arrow * .55,
      guide,
    );

    final mode = settings.floorTile || settings.floorMode == 'tile'
        ? 'ПЛИТКА'
        : settings.floorMode == 'none'
            ? 'БЕЗ ПОКРЫТИЯ'
            : settings.laminatePattern == 'herringbone'
            ? 'ЁЛОЧКА'
            : 'ЛАМИНАТ';
    final label = '$mode • ${directionDeg.round() % 360}°';
    final text = TextPainter(
      text: TextSpan(
        text: label,
        style: const TextStyle(
          color: ZamerColors.textPrimary,
          fontSize: 9,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final chip = Rect.fromCenter(
      center: Offset(center.dx, center.dy + radius + 18),
      width: text.width + 28,
      height: text.height + 10,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(chip, const Radius.circular(7)),
      Paint()..color = ZamerColors.surfaceLow.withValues(alpha: .96),
    );
    canvas.drawCircle(
      Offset(chip.left + 11, chip.center.dy),
      4,
      Paint()..color = preset.color,
    );
    text.paint(
      canvas,
      Offset(chip.left + 20, chip.center.dy - text.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant FloorFinishPlanOverlayPainter oldDelegate) => true;
}

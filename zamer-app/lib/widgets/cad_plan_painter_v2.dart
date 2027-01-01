import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'cad_dimension_layout.dart';

import '../design_system/zamer_tokens.dart';
import '../models/models.dart';
import 'cad_focus.dart';
import '../services/doorway_floor_service.dart';
import '../services/geometry_service.dart';
import '../services/herringbone_layout.dart';
import '../services/material_catalog.dart';
import '../services/layout_service.dart';
import '../services/floor_finish.dart';
import '../renderer3d/floor_grout_geometry.dart';
import '../services/plan_visibility_service.dart';
import '../services/room_interior_dimensions_service.dart';
import '../services/space_check_service.dart';
import '../services/plan_object_paint_order.dart';
import 'cad_wall_join_geometry.dart';
import 'cad_contact_shadow_painter.dart';
import 'top_view_object_renderer.dart';

/// UI KIT 02 CAD renderer for +78.
///
/// Floor finishes use the same room material parameters that feed 3D: plank
/// sizes, tile sizes, offsets, direction and layout mode. Furniture is rendered
/// by [TopViewObjectRenderer] with detailed top-view symbols instead of generic
/// rectangles.
/// A renderer can use imported top-view artwork and return true when painted.
/// A false result falls back to the shared vector symbol.
typedef ObjectTopViewPainter = bool Function(
  Canvas canvas,
  PlanObject object,
  Offset center,
  double mmToPx,
);

class CadPlanPainterV2 extends CustomPainter {
  CadPlanPainterV2({
    required this.floor,
    required this.mmToPx,
    required this.origin,
    this.selectedWallId,
    this.focus,
    this.showGrid = true,
    this.showDimensions = true,
    this.zoom = 1.0,
    this.showOpeningDimensions = false,
    this.blueprint = false,
    this.showDepth = true,
    this.projectionOverlay = false,
    this.drawTopView,
    Set<ProjectLayer>? visibleLayers,
    Set<PlanDisplayLayer>? visibleCategories,
    Set<PlanCollisionKind>? collisionKinds,
  }) : visibleLayers = visibleLayers ?? ProjectLayer.values.toSet(),
       visibleCategories = visibleCategories ?? (PlanDisplayLayer.values.toSet()
         ..remove(PlanDisplayLayer.axisDimensions)),
       collisionKinds = collisionKinds ?? <PlanCollisionKind>{};

  final FloorPlan floor;
  final double mmToPx;
  final Offset origin;
  final String? selectedWallId;
  final CadFocus? focus;
  final bool showGrid;
  final bool showDimensions;
  final double zoom;
  final bool showOpeningDimensions;
  final bool blueprint;
  final bool showDepth;
  final bool projectionOverlay;
  final ObjectTopViewPainter? drawTopView;
  final Set<ProjectLayer> visibleLayers;
  final Set<PlanDisplayLayer> visibleCategories;
  final Set<PlanCollisionKind> collisionKinds;

  Offset _p(PlanNode n) => origin + Offset(n.xMm * mmToPx, n.yMm * mmToPx);
  Offset _q(math.Point<double> p) => origin + Offset(p.x * mmToPx, p.y * mmToPx);

  @override
  void paint(Canvas canvas, Size size) {
    if (!projectionOverlay) _background(canvas, size);
    final faces = GeometryService.roomFaces(floor);
    final wallBodies = !projectionOverlay && visibleCategories.contains(PlanDisplayLayer.walls)
        ? CadWallJoinGeometry.bodies(
            floor: floor, mmToPx: mmToPx, origin: origin,
            visibleLayers: visibleLayers,
          )
        : null;
    if(blueprint && !projectionOverlay){
      for(final face in faces){
        final path=_roomPath(face);
        final bounds=path.getBounds();
        if(bounds.isEmpty) continue;
        canvas.drawPath(path,Paint()..shader=const LinearGradient(
          begin:Alignment.topLeft,end:Alignment.bottomRight,
          colors:[Color(0xfffffdf7),Color(0xfff6f1e9),Color(0xffeae2d7)]
        ).createShader(bounds));
      }
      if(visibleCategories.contains(PlanDisplayLayer.floorFinishes)){
        for(final face in faces){
          final meta=_metaFor(face);
          if(meta==null)continue;
          final path=_roomPath(face);
          if(!path.getBounds().overlaps(canvas.getLocalClipBounds()))continue;
          canvas.save();canvas.clipPath(path);
          _ivoryJoints(canvas,face,meta.materials);
          canvas.restore();
        }
      }
      if (visibleCategories.contains(PlanDisplayLayer.openings)) {
        _windowLight(canvas, faces);
      }
      if(wallBodies!=null){
        final u=1.0/math.max(.28,zoom);
        for(final body in wallBodies.values){
          if(body.getBounds().isEmpty) continue;
          canvas.drawPath(body.shift(Offset(-3*u,5*u)),Paint()
            ..color=const Color(0x50442f1b)
            ..maskFilter=MaskFilter.blur(BlurStyle.normal,4*u));
          canvas.drawPath(body.shift(Offset(-.8*u,1.5*u)),Paint()
            ..color=const Color(0x80524130));
        }
      }
    }
    if (!blueprint && !projectionOverlay && visibleCategories.contains(PlanDisplayLayer.floorFinishes)) {
      _rooms(canvas, faces);
    }
    if (showDepth && wallBodies != null) {
      _wallContacts(canvas, faces, wallBodies);
    }
    if (!projectionOverlay) _objects(canvas);
    // Keep walls and opening symbols legible above intersecting furniture.
    // Collision overlays still paint last, above the solid wall body.
    if (wallBodies != null) _walls(canvas, wallBodies);
    // Opening visibility is independent of the wall-body layer. Replay
    // thresholds and symbols even when the wall silhouettes are hidden.
    if (!projectionOverlay &&
        visibleCategories.contains(PlanDisplayLayer.openings)) {
      _openingPass(canvas, faces);
    }
    if (visibleCategories.contains(PlanDisplayLayer.engineering)) {
      _services(canvas);
    }
    if (visibleCategories.contains(PlanDisplayLayer.electrical)) {
      _electrical(canvas);
    }
    if(blueprint&&!projectionOverlay){
      if(focus?.room!=null&&focus!.dimOthers){
        for(final face in faces){
          if(face.key!=focus!.room)canvas.drawPath(_roomPath(face),Paint()..color=const Color(0x28574232));
        }
      }
      if(mmToPx*zoom>=.045)_journalDots(canvas,faces);
    }
    _highlight(canvas, faces);
    final layout = CadDimensionLayout(zoom);
    if (showDimensions) {
      if (visibleCategories.contains(PlanDisplayLayer.dimensions)) {
        _innerDimensions(canvas, faces, layout);
      }
      // Axial labels are engineering reference data. They are opt-in:
      // room measurements always refer to inside corners, not these axes.
      if (visibleCategories.contains(PlanDisplayLayer.axisDimensions)) {
        _outerDimensions(canvas);
      }
      if (focus == null || focus!.all) _controlDimensions(canvas);
    }
    if (visibleCategories.contains(PlanDisplayLayer.roomLabels) &&
        (!blueprint || focus == null || focus!.all || mmToPx * zoom >= .032)) {
      _roomLabels(canvas, faces, layout);
    }
    if (collisionKinds.isNotEmpty) _collisionOverlay(canvas);
  }

  void _background(Canvas canvas, Size size) {
    // Do not paint thousands of full-length grid lines on the extended
    // virtual canvas; Flutter supplies the visible local clip rectangle.
    final visible = canvas.getLocalClipBounds().intersect(Offset.zero & size);
    if (visible.isEmpty) return;
    canvas.drawRect(visible, Paint()..color = blueprint ? const Color(0xffeee8df) : ZamerColors.background);
    if (!showGrid) return;

    var minor=250*mmToPx;
    if(minor<=0 || !minor.isFinite)return;
    if(blueprint){
      final z=math.max(.28,zoom);
      while(minor*z<12){minor*=2;}
      while(minor*z>36){minor/=2;}
    }else if(minor<8){return;}

    final minorPaint = Paint()
      ..color = blueprint?const Color(0x19a18d76):const Color(0xFF183039).withValues(alpha:.32)
      ..strokeWidth = blueprint ? .55/math.max(.28,zoom):.48;
    final majorPaint = Paint()
      ..color = blueprint?const Color(0x30947e66):const Color(0xFF29434A).withValues(alpha:.46)
      ..strokeWidth = blueprint ? .8/math.max(.28,zoom):.72;

    final gridX = origin.dx +
        ((visible.left - origin.dx) / minor).floor() * minor;
    final gridY = origin.dy +
        ((visible.top - origin.dy) / minor).floor() * minor;
    for (double x = gridX; x <= visible.right; x += minor) {
      final index = ((x - origin.dx) / minor).round().abs();
      canvas.drawLine(
        Offset(x, visible.top),
        Offset(x, visible.bottom),
        index % 4 == 0 ? majorPaint : minorPaint,
      );
    }
    for (double y = gridY; y <= visible.bottom; y += minor) {
      final index = ((y - origin.dy) / minor).round().abs();
      canvas.drawLine(
        Offset(visible.left, y),
        Offset(visible.right, y),
        index % 4 == 0 ? majorPaint : minorPaint,
      );
    }
  }

  RoomMeta? _metaFor(RoomFace face) {
    for (final meta in floor.roomMetas) {
      if (meta.faceKey == face.key) return meta;
    }
    return null;
  }

  // Work in room coordinates. Clip before furniture and dimensions are
  // painted, so light can never bleach the symbols or cross room boundaries.
  void _windowLight(Canvas canvas, List<RoomFace> faces) {
    final clip = canvas.getLocalClipBounds();
    for (final face in faces) {
      final room = _roomPath(face);
      final bounds = room.getBounds();
      if (bounds.isEmpty || !bounds.overlaps(clip)) continue;
      for (final id in face.edges.map((e) => e.wallId).toSet()) {
        final wall = floor.wallById(id);
        if (wall == null || wall.demolition || !visibleLayers.contains(wall.projectLayer) ||
            wall.openings.isEmpty || wall.isCurved) continue;
        final a = floor.nodeById(wall.startNodeId);
        final b = floor.nodeById(wall.endNodeId);
        if (a == null || b == null) continue;
        final axis = _p(b) - _p(a);
        if (axis.distance < .001) continue;
        final along = axis / axis.distance;
        for (final window in wall.openings) {
          if (window.type != OpeningType.window || window.widthMm <= 0) continue;
          final half = window.widthMm * mmToPx * .5;
          final mid = _p(a) + along * (window.offsetFromStartMm * mmToPx + half);
          var normal = Offset(-along.dy, along.dx);
          final inset = (wall.thicknessMm * .5 + 15) * mmToPx;
          if (!room.contains(mid + normal * inset)) normal = -normal;
          if (!room.contains(mid + normal * inset)) continue;
          final start = mid + normal * (wall.thicknessMm * .5 * mmToPx);
          final reach = (window.heightMm * 1.8).clamp(1350.0, 3600.0).toDouble() * mmToPx;
          final tip = start + normal * reach +
              along * (along.dx * .32 + along.dy * .22) * reach;
          final spread = half + reach * .12;
          final beam = Path()..addPolygon([start - along * half, start + along * half,
            tip + along * spread, tip - along * spread], true);
          canvas.save();
          canvas.clipPath(room);
          if(half*zoom>12){
            final sill=start+normal*(65*mmToPx);
            final edge=along*(half+45*mmToPx);
            canvas.drawLine(sill-edge,sill+edge,Paint()..strokeWidth=125*mmToPx
              ..color=const Color(0x664a3928)..maskFilter=MaskFilter.blur(BlurStyle.normal,40*mmToPx));
            canvas.drawLine(start-edge,start+edge,Paint()..strokeWidth=150*mmToPx..color=const Color(0xfffdfbf4));
          }
          final halo = Rect.fromCircle(center: start, radius: reach * .9 + half * .6);
          canvas.drawRect(halo, Paint()..shader = const RadialGradient(
            colors: [Color(0x9ffffdf2), Color(0x55ffe0a2), Color(0x00ffdfac)],
            stops: [0, .45, 1]).createShader(halo));
          if(half*zoom>16){
            canvas.drawLine(start,tip,Paint()..strokeWidth=math.max(.6/zoom,half*.04)
              ..maskFilter=MaskFilter.blur(BlurStyle.normal,half*.055)
              ..shader=ui.Gradient.linear(start,tip,const [Color(0x53432e14),Color(0x00432e14)]));
          }
          canvas.drawPath(beam, Paint()
            ..maskFilter = MaskFilter.blur(BlurStyle.normal, math.min(half * .20, 105 * mmToPx))
            ..shader = ui.Gradient.linear(start, tip,
              const [Color(0xccfffef9), Color(0x99ffedbe), Color(0x00ffebba)],
              const [0, .46, 1]));
          canvas.restore();
        }
      }
    }
  }

  Path _roomPath(RoomFace face) {
    final path = Path();
    if (face.innerPolygon.isEmpty) return path;
    final first = _q(face.innerPolygon.first);
    path.moveTo(first.dx, first.dy);
    for (final point in face.innerPolygon.skip(1)) {
      final p = _q(point);
      path.lineTo(p.dx, p.dy);
    }
    path.close();
    return path;
  }

  /// Render room finishes beyond the inner wall face so the same board/tile
  /// grid can be replayed inside the wall-thickness doorway patch.
  /// Padding in whole repeat units retains plank/tile phase; even wood rows
  /// preserve the half-board staggering when used.
  Rect _finishRenderBounds(RoomFace face, RoomMaterialSettings settings) {
    final rect = _roomPath(face).getBounds();
    final preset = MaterialCatalog.byId(settings.floorMaterialId);
    final pattern = settings.floorMode == 'tile' ? 'tile' : preset.pattern;
    double repeatPad(double minimum, double repeat) {
      return math.max(2, (minimum / repeat).ceil() + 1).toDouble() * repeat;
    }
    var padX = 140.0, padY = 140.0;
    if (pattern == 'tile') {
      padX = repeatPad(140, math.max(16.0, settings.tileWidthMm * mmToPx));
      padY = repeatPad(140, math.max(16.0, settings.tileHeightMm * mmToPx));
    } else if (pattern == 'wood' &&
        settings.laminatePattern != 'herringbone') {
      final length = math.max(28.0, settings.laminatePlankLengthMm * mmToPx);
      final width = math.max(8.0, settings.laminatePlankWidthMm * mmToPx);
      padX = repeatPad(140, length);
      // Keep an even number of board rows to preserve staggered joints.
      padY = ((math.max(2, (140 / width).ceil() + 1) / 2).ceil() * 2)
          .toDouble() * width;
    }
    return Rect.fromLTRB(
      rect.left - padX, rect.top - padY,
      rect.right + padX, rect.bottom + padY,
    );
  }

  // Keep the module in physical millimetres. Only the line weight is in
  // screen pixels. The camera crop never becomes the origin of a new row.
  void _ivoryJoints(Canvas canvas,RoomFace face,RoomMaterialSettings s){
    final mode=FloorFinish.mode(s);
    if(mode=='none'||mmToPx<=0)return;
    final tile=mode=='tile';
    final w=(tile?s.tileWidthMm:s.laminatePlankLengthMm)*mmToPx;
    final h=(tile?s.tileHeightMm:s.laminatePlankWidthMm)*mmToPx;
    final z=math.max(.04,zoom);
    if(!w.isFinite||!h.isFinite||math.min(w,h)*z<1.6)return;
    final anchor=_q(LayoutService.floorPatternAnchor(floor,face));
    final a=(tile?LayoutService.tileDirection(s):s.floorDirectionDeg)*math.pi/180;
    canvas.save();
    canvas.translate(anchor.dx,anchor.dy);canvas.rotate(a);
    canvas.translate(-anchor.dx,-anchor.dy);
    final b=canvas.getLocalClipBounds();
    if(b.isEmpty||!b.isFinite){canvas.restore();return;}
    final tint=MaterialCatalog.byId(s.floorMaterialId).color;
    final base=Color.lerp(const Color(0xfffaf7f1),tint,tile ? 0.15 : 0.19)!;
    final detail = ((math.min(w,h)*z - 3) / 18).clamp(0.0,1.0).toDouble();
    final shadow=Paint()..style=PaintingStyle.stroke
      ..color=const Color(0xff79684f).withValues(alpha: (tile ? .085 : .052) + .060 * detail)
      ..strokeWidth=math.max((tile ? 0.60 : 0.48)/z,mmToPx*(tile?s.floorTileGroutMm:1.2));
    if(!tile&&s.laminatePattern=='herringbone'){
      _herringbone(canvas,b,s,base,anchor);
    }else{
      final phase=anchor+Offset(tile?s.tileOffsetXMm:s.laminateOffsetXMm,
          tile?s.tileOffsetYMm:s.laminateOffsetYMm)*mmToPx;
      final pattern=tile?s.tilePattern:s.laminateOffsetMode;
      final lines=Path(),shades=[for(final c in [base,Color.lerp(base,Colors.white,.17)!,
        Color.lerp(base,const Color(0xffc7b69d),.055)!]) Paint()..color=c];
      final last=((b.bottom-phase.dy)/h).ceil();
      for(var row=((b.top-phase.dy)/h).floor();row<last;row++){
        final y=phase.dy+row*h;
        final ox=phase.dx+(switch(pattern){
          'half'=>row.isOdd?w/2:0.0,'third'=>(row%3)*w/3,_=>0.0});
        lines..moveTo(b.left,y)..lineTo(b.right,y);
        final end=((b.right-ox)/w).ceil();
        for(var col=((b.left-ox)/w).floor();col<end;col++){
          final x=ox+col*w;
          canvas.drawRect(Rect.fromLTWH(x,y,w,h),shades[((row*37)^(col*13))%3]);
          lines..moveTo(x,y)..lineTo(x,y+h);
        }
      }
      if(math.min(w,h)*z>8){
        canvas.drawPath(lines.shift(Offset(.7/z,.7/z)),Paint()
          ..style=PaintingStyle.stroke..strokeWidth=.42/z..color=const Color(0x53ffffff));
      }
      canvas.drawPath(lines,shadow);
    }
    canvas.restore();
  }

  void _rooms(Canvas canvas, List<RoomFace> faces) {
    for (final face in faces) {
      if (face.innerPolygon.length < 3) continue;
      final path = _roomPath(face);
      final meta = _metaFor(face);
      final settings = meta?.materials ?? RoomMaterialSettings();
      final preset = MaterialCatalog.byId(settings.floorMaterialId);
      final base = Color.lerp(preset.color, const Color(0xFF11181B), .16)!;

      canvas.save();
      canvas.clipPath(path);
      canvas.drawPath(path, Paint()..color = base);
      _drawFinish(canvas, _finishRenderBounds(face, settings), settings, preset, face);
      canvas.restore();
    }
  }

  void _drawFinish(
    Canvas canvas,
    Rect bounds,
    RoomMaterialSettings settings,
    VisualMaterialPreset preset,
    RoomFace face,
  ) {
    final mode = FloorFinish.mode(settings);
    if (mode == 'none') return;
    final pattern = mode == 'tile' ? 'tile' : preset.pattern;
    final anchor = LayoutService.floorPatternAnchor(floor, face);
    final center = _q(anchor);
    final directionDeg = pattern == 'tile'
        ? LayoutService.tileDirection(settings) : settings.floorDirectionDeg;
    final direction = directionDeg * math.pi / 180;
    // Rotate the bounds back into material axes, not around the viewport.
    // The clipping path remains in world coordinates, including door patches.
    Offset local(Offset p) {
      final d = p - center;
      return center + Offset(d.dx * math.cos(direction) + d.dy * math.sin(direction),
          -d.dx * math.sin(direction) + d.dy * math.cos(direction));
    }
    final corners = [bounds.topLeft, bounds.topRight, bounds.bottomLeft, bounds.bottomRight]
        .map(local).toList();
    final localBounds = Rect.fromLTRB(
      corners.map((p) => p.dx).reduce(math.min),
      corners.map((p) => p.dy).reduce(math.min),
      corners.map((p) => p.dx).reduce(math.max),
      corners.map((p) => p.dy).reduce(math.max),
    );
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(direction);
    canvas.translate(-center.dx, -center.dy);

    if (settings.laminatePattern == 'herringbone' && pattern == 'wood') {
      _herringbone(canvas, localBounds, settings, preset.color, center);
    } else if (pattern == 'wood') {
      _wood(canvas, localBounds, settings, preset.color, center);
    } else if (pattern == 'tile') {
      _tile(canvas, localBounds, settings, preset, center);
    } else if (pattern == 'brick') {
      _brick(canvas, bounds, preset.color);
    } else if (pattern == 'concrete') {
      _concrete(canvas, bounds, preset.color);
    } else {
      _surfaceNoise(canvas, bounds, preset.color, density: .45);
    }
    canvas.restore();
    // The same engine-neutral millimetre seam quads used by the GPU.
    // The padded polygon permits the existing doorway clipping to show the
    // continuous pattern; the caller clips to the exact visible room/door.
    if (pattern == 'tile' || (pattern == 'wood' &&
        settings.laminatePattern != 'herringbone')) {
      final polygon = [bounds.topLeft, bounds.topRight, bounds.bottomRight, bounds.bottomLeft]
          .map((p) => math.Point<double>((p.dx-origin.dx)/mmToPx,
              (p.dy-origin.dy)/mmToPx)).toList();
      final tile = pattern == 'tile';
      final quads = buildFloorTileGroutQuads(
        polygonMm: polygon, anchorXMm: anchor.x, anchorYMm: anchor.y,
        directionDeg: directionDeg,
        tileWidthMm: tile ? settings.tileWidthMm : settings.laminatePlankLengthMm,
        tileHeightMm: tile ? settings.tileHeightMm : settings.laminatePlankWidthMm,
        offsetXMm: tile ? settings.tileOffsetXMm : settings.laminateOffsetXMm,
        offsetYMm: tile ? settings.tileOffsetYMm : settings.laminateOffsetYMm,
        groutMm: tile ? settings.floorTileGroutMm : 1.2,
        pattern: tile ? settings.tilePattern : settings.laminateOffsetMode,
      );
      final paint = Paint()..color = (tile ? const Color(0xFF777B7C)
          : Color.lerp(preset.color, Colors.black, .56)!).withValues(alpha: .64);
      final path = Path();
      for (final quad in quads) {
        final points = quad.pointsMm.map(_q).toList();
        if (points.length != 4) continue;
        path.moveTo(points.first.dx, points.first.dy);
        for (final p in points.skip(1)) { path.lineTo(p.dx, p.dy); }
        path.close();
      }
      canvas.drawPath(path, paint);
    }
  }

  void _wood(
    Canvas canvas,
    Rect bounds,
    RoomMaterialSettings settings,
    Color base,
    Offset anchor,
  ) {
    final plankW = math.max(1.0, settings.laminatePlankWidthMm * mmToPx);
    final plankL = math.max(1.0, settings.laminatePlankLengthMm * mmToPx);
    // Tiles and board COLOR must use one persistent world grid. Previously
    // the first row was bounds.top, so changing the painter's clipping/fitted
    // viewport shifted the random shades even while the joints stayed put.
    // Projects with a picked start point use its exact world coordinate,
    // including older files where the saved phase was room-relative.
    final startX = anchor.dx + settings.laminateOffsetXMm * mmToPx;
    final startY = anchor.dy + settings.laminateOffsetYMm * mmToPx;
    final grain = Paint()
      ..color = Color.lerp(base, Colors.white, .42)!.withValues(alpha: .13)
      ..strokeWidth = math.max(.07, .3 * mmToPx);

    final minRow = ((bounds.top - startY) / plankW).floor() - 1;
    final maxRow = ((bounds.bottom - startY) / plankW).ceil() + 1;
    for (var row = minRow; row <= maxRow; row++) {
      final y = startY + row * plankW;
      final halfShift = switch (settings.laminateOffsetMode) {
        'half' => row.isOdd ? plankL / 2 : 0.0,
        'third' => (row % 3) * plankL / 3,
        _ => 0.0,
      };
      final xAnchor = startX + halfShift;
      final minColumn = ((bounds.left - xAnchor) / plankL).floor() - 1;
      final maxColumn = ((bounds.right - xAnchor) / plankL).ceil() + 1;

      for (var column = minColumn; column <= maxColumn; column++) {
        final x = xAnchor + column * plankL;
        // Stable board identity from integer floor-world row/column indices,
        // independent of camera scale, pan, viewport and clip bounds.
        final hash = ((column * 73856093) ^ (row * 19349663)) & 0x7fffffff;
        final variation = hash % 7;
        canvas.drawRect(
          Rect.fromLTWH(x, y, plankL, plankW),
          Paint()..color = variation.isEven
              ? Colors.white.withValues(alpha: .035)
              : Colors.black.withValues(alpha: .024),
        );

        final seed = (hash % 5) / 5;
        final gy = y + plankW * (.28 + seed * .42);
        canvas.drawLine(
          Offset(x + plankL * .08, gy),
          Offset(x + plankL * .88, gy + plankW * .04), grain,
        );
      }
    }
  }

  void _herringbone(
    Canvas canvas,
    Rect bounds,
    RoomMaterialSettings settings,
    Color base,
    Offset anchor,
  ) {
    final plankLength = math.max(1.0, settings.laminatePlankLengthMm * mmToPx);
    final plankWidth = math.max(1.0, settings.laminatePlankWidthMm * mmToPx);
    final padding = plankLength + plankWidth * 2;
    final boards = buildHerringboneBoards(
      minX: bounds.left - padding,
      minY: bounds.top - padding,
      maxX: bounds.right + padding,
      maxY: bounds.bottom + padding,
      plankLength: plankLength,
      plankWidth: plankWidth,
      offsetX: anchor.dx + settings.laminateOffsetXMm * mmToPx,
      offsetY: anchor.dy + settings.laminateOffsetYMm * mmToPx,
    );
    final joint = Paint()
      ..color = blueprint ? const Color(0x3679684f)
          : Color.lerp(base, Colors.black, .60)!.withValues(alpha: .44)
      ..style = PaintingStyle.stroke
      ..strokeWidth = blueprint ? .46/math.max(.04,zoom) : math.max(.07, .45 * mmToPx);
    final shades = <Paint>[
      Paint()..color = Color.lerp(base, Colors.white, .06)!,
      Paint()..color = Color.lerp(base, Colors.black, blueprint ? .014 : .035)!,
      Paint()..color = base,
    ];

    // Stable board shade by world motif index, not the order the list was
    // clipped/generated. Zooming must never repaint the same physical board
    // with an unrelated color.
    final r = plankLength / math.sqrt2;
    final q = plankWidth / math.sqrt2;
    final stepX = 2 * r, stepY = 2 * q;
    final phaseX = anchor.dx + settings.laminateOffsetXMm * mmToPx;
    final phaseY = anchor.dy + settings.laminateOffsetYMm * mmToPx;
    for (final board in boards) {
      if (board.points.length != 4) continue;
      final path = Path()
        ..moveTo(board.points[0].x, board.points[0].y)
        ..lineTo(board.points[1].x, board.points[1].y)
        ..lineTo(board.points[2].x, board.points[2].y)
        ..lineTo(board.points[3].x, board.points[3].y)
        ..close();
      final correction = board.variant == 1 ? r - q : 0.0;
      final column = ((board.points[0].x - correction - phaseX) / stepX)
          .round();
      final row = ((board.points[0].y - correction - phaseY) / stepY)
          .round();
      final shade = (((column * 73856093) ^ (row * 19349663) ^
          board.variant) & 0x7fffffff) % shades.length;
      canvas.drawPath(path, shades[shade]);
      canvas.drawPath(path, joint);
    }
  }

  void _tile(
    Canvas canvas,
    Rect bounds,
    RoomMaterialSettings settings,
    VisualMaterialPreset preset,
    Offset anchor,
  ) {
    final tileW = math.max(1.0, settings.tileWidthMm * mmToPx);
    final tileH = math.max(1.0, settings.tileHeightMm * mmToPx);
    final startX = anchor.dx + settings.tileOffsetXMm * mmToPx;
    final startY = anchor.dy + settings.tileOffsetYMm * mmToPx;
    final minRow = ((bounds.top - startY) / tileH).floor() - 1;
    final maxRow = ((bounds.bottom - startY) / tileH).ceil() + 1;
    for (var row = minRow; row <= maxRow; row++) {
      final y = startY + row * tileH;
      final shift = switch (settings.tilePattern) {
        'half' => row.isOdd ? tileW / 2 : 0.0,
        'third' => (row % 3) * tileW / 3,
        _ => 0.0,
      };
      final xAnchor = startX + shift;
      final minCol = ((bounds.left - xAnchor) / tileW).floor() - 1;
      final maxCol = ((bounds.right - xAnchor) / tileW).ceil() + 1;
      for (var column = minCol; column <= maxCol; column++) {
        final x = xAnchor + column * tileW;
        final variant = (((column * 73856093) ^ (row * 19349663))
            & 0x7fffffff) % 5;
        canvas.drawRect(Rect.fromLTWH(x, y, tileW, tileH),
          Paint()..color = variant.isEven
            ? Colors.white.withValues(alpha: .029)
            : Colors.black.withValues(alpha: .018));
      }
    }
    if (preset.id.contains('marble')) {
      _marbleVeins(canvas, bounds, preset.color);
    } else if (preset.id.contains('terrazzo')) {
      _terrazzo(canvas, bounds, preset.color);
    } else if (preset.id.contains('stone') || preset.id.contains('travertine')) {
      _surfaceNoise(canvas, bounds, preset.color, density: .9);
    } else if (preset.id.contains('concrete')) {
      _surfaceNoise(canvas, bounds, preset.color, density: .65);
    }
  }

  void _brick(Canvas canvas, Rect bounds, Color base) {
    final h = math.max(9.0, 70 * mmToPx);
    final w = math.max(24.0, 240 * mmToPx);
    final line = Paint()
      ..color = Color.lerp(base, Colors.black, .55)!.withValues(alpha: .38)
      ..strokeWidth = .55;
    var row = 0;
    for (double y = bounds.top; y <= bounds.bottom; y += h) {
      canvas.drawLine(Offset(bounds.left, y), Offset(bounds.right, y), line);
      final shift = row.isOdd ? w / 2 : 0.0;
      for (double x = bounds.left - w + shift; x <= bounds.right + w; x += w) {
        canvas.drawLine(Offset(x, y), Offset(x, y + h), line);
      }
      row++;
    }
  }

  void _concrete(Canvas canvas, Rect bounds, Color base) {
    _surfaceNoise(canvas, bounds, base, density: 1.1);
    final wash = Paint()
      ..color = Colors.white.withValues(alpha: .035)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    for (var i = 0; i < 6; i++) {
      final y = bounds.top + bounds.height * (i + 1) / 7;
      final path = Path()..moveTo(bounds.left, y);
      for (var j = 1; j <= 5; j++) {
        final x = bounds.left + bounds.width * j / 5;
        path.lineTo(x, y + math.sin(i * 1.7 + j) * 3.0);
      }
      canvas.drawPath(path, wash);
    }
  }

  void _surfaceNoise(
    Canvas canvas,
    Rect bounds,
    Color base, {
    required double density,
  }) {
    final area = (bounds.width * bounds.height / 900).clamp(8, 120).round();
    final count = (area * density).round();
    for (var i = 0; i < count; i++) {
      final sx = math.sin(i * 12.9898) * 43758.5453;
      final sy = math.sin(i * 78.233 + 3.7) * 24634.6345;
      final fx = sx - sx.floorToDouble();
      final fy = sy - sy.floorToDouble();
      final p = Offset(
        bounds.left + bounds.width * fx.abs(),
        bounds.top + bounds.height * fy.abs(),
      );
      canvas.drawCircle(
        p,
        .45 + (i % 3) * .25,
        Paint()
          ..color = Color.lerp(base, Colors.black, .48)!
              .withValues(alpha: .10 + (i % 4) * .018),
      );
    }
  }

  void _marbleVeins(Canvas canvas, Rect bounds, Color base) {
    final paint = Paint()
      ..color = Color.lerp(base, const Color(0xFF6F7478), .68)!
          .withValues(alpha: .23)
      ..style = PaintingStyle.stroke
      ..strokeWidth = .65;
    for (var i = 0; i < 5; i++) {
      final path = Path();
      final startY = bounds.top + bounds.height * (i + .6) / 5.6;
      path.moveTo(bounds.left - 8, startY);
      for (var j = 1; j <= 7; j++) {
        final x = bounds.left + bounds.width * j / 7;
        final y = startY + math.sin(i * 2.4 + j * 1.15) * 7;
        path.lineTo(x, y);
      }
      canvas.drawPath(path, paint);
    }
  }

  void _terrazzo(Canvas canvas, Rect bounds, Color base) {
    final colors = <Color>[
      Color.lerp(base, Colors.black, .55)!,
      Color.lerp(base, const Color(0xFFB77D69), .45)!,
      Color.lerp(base, const Color(0xFF758794), .50)!,
    ];
    final count = (bounds.width * bounds.height / 550).clamp(16, 110).round();
    for (var i = 0; i < count; i++) {
      final x = bounds.left + bounds.width * ((math.sin(i * 19.4) + 1) / 2);
      final y = bounds.top + bounds.height * ((math.cos(i * 13.7) + 1) / 2);
      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(x, y),
          width: 1.2 + (i % 3) * .7,
          height: .9 + ((i + 1) % 3) * .55,
        ),
        Paint()..color = colors[i % colors.length].withValues(alpha: .32),
      );
    }
  }

  void _wallContacts(
    Canvas canvas, List<RoomFace> faces, Map<ProjectLayer, Path> bodies,
  ) {
    if (faces.isEmpty) return;
    var body = Path();
    for (final path in bodies.values) {
      body = Path.combine(PathOperation.union, body, path);
    }
    // Cut openings before filtering so no dark stripe crosses a doorway.
    if (visibleCategories.contains(PlanDisplayLayer.openings)) {
      final cuts = Path();
      for (final wall in floor.walls) {
        final layer = wall.demolition ? ProjectLayer.demolition : wall.projectLayer;
        if (!visibleLayers.contains(layer) || wall.isCurved) continue;
        final a = floor.nodeById(wall.startNodeId);
        final b = floor.nodeById(wall.endNodeId);
        if (a == null || b == null) continue;
        final vector = _p(b) - _p(a);
        final length = vector.distance;
        if (length < .01) continue;
        final unit = vector / length;
        final normal = Offset(-unit.dy, unit.dx);
        final half = wall.thicknessMm * mmToPx / 2 + 2;
        for (final opening in wall.openings) {
          final start = _p(a) + unit *
              (opening.offsetFromStartMm * mmToPx).clamp(0.0, length).toDouble();
          final end = _p(a) + unit *
              ((opening.offsetFromStartMm + opening.widthMm) * mmToPx)
                  .clamp(0.0, length).toDouble();
          cuts.addPolygon([
            start - normal * half, end - normal * half,
            end + normal * half, start + normal * half,
          ], true);
        }
      }
      body = Path.combine(PathOperation.difference, body, cuts);
    }
    final rooms = Path();
    for (final face in faces) {
      rooms.addPath(_roomPath(face), Offset.zero);
    }
    canvas.save();
    canvas.clipPath(rooms);
    canvas.drawPath(
      body,
      Paint()
        ..color = const Color(0xFF17201B).withValues(alpha: .30)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal, math.max(.6, 34 * mmToPx),
        ),
    );
    canvas.drawPath(
      body,
      Paint()
        ..color = const Color(0xFF17201B).withValues(alpha: .14)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal, math.max(.4, 8 * mmToPx),
        ),
    );
    canvas.restore();
  }

  void _walls(
    Canvas canvas, Map<ProjectLayer, Path> bodies,
  ) {
    const colors = <ProjectLayer, Color>{
      ProjectLayer.existing: Color(0xFF353B3C),
      ProjectLayer.demolition: ZamerColors.danger,
      ProjectLayer.proposed: Color(0xFF5FD189),
    };
    for (final layer in ProjectLayer.values) {
      if (!visibleLayers.contains(layer)) continue;
      canvas.drawPath(
        bodies[layer]!,
        Paint()..color = blueprint && layer==ProjectLayer.existing ? const Color(0xfffffefa) : colors[layer]!,
      );
      if(blueprint){
        final body=bodies[layer]!;
        final u=1.0/math.max(.28,zoom);
        canvas.save();
        canvas.clipPath(body);
        canvas.drawPath(body.shift(Offset(-.85*u,.85*u)),Paint()
          ..style=PaintingStyle.stroke..strokeWidth=1.7*u..color=const Color(0x26a58b6a));
        canvas.restore();
      }else if (showDepth) {
        // Fixed plan-space bevel: its light direction cannot turn with furniture.
        final edge = (10 * mmToPx).clamp(.55, 2.8).toDouble();
        final body = bodies[layer]!;
        canvas.drawPath(
          Path.combine(PathOperation.difference, body,
              body.shift(Offset(edge, edge))),
          Paint()..color = Colors.white.withValues(alpha: .20),
        );
        canvas.drawPath(
          Path.combine(PathOperation.difference, body,
              body.shift(Offset(-edge, -edge))),
          Paint()..color = Colors.black.withValues(alpha: .22),
        );
      }
      // A neutral silhouette edge separates the cut wall from pale finishes.
      // The merged body has no internal seams or exterior scene shadow.
      canvas.drawPath(
        bodies[layer]!,
        Paint()
          ..color = blueprint ? const Color(0xffae9f8c) : const Color(0xFF8C9390)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .65
          ..strokeJoin = StrokeJoin.miter,
      );
    }

    // Selection is a thin centreline highlight, not a full-width orange
    // stroke. A selected 100-mm partition should never conceal its
    // 300-mm host wall or look like an extra thick orange slab.
    if (focus == null && selectedWallId != null) {
      final wall = floor.wallById(selectedWallId!);
      if (wall != null && !wall.isCurved) {
        final a = floor.nodeById(wall.startNodeId);
        final b = floor.nodeById(wall.endNodeId);
        if (a != null && b != null) {
          canvas.drawLine(
            _p(a), _p(b),
            Paint()
              ..color = blueprint ? const Color(0xffb5662b) : ZamerColors.accent
              ..strokeWidth = math.max(1.6, wall.thicknessMm * mmToPx * .11)
              ..strokeCap = StrokeCap.butt,
          );
        }
      }
    }
  }

  void _journalDots(Canvas canvas,List<RoomFace> faces){
    final r=5.0/zoom;
    final drawn=<Offset>[];
    void dot(Offset p){
      if(drawn.any((q)=>(p-q).distance<r*3))return;
      drawn.add(p);
      canvas.drawCircle(p,r,Paint()..color=const Color(0xfffffaf2));
      canvas.drawCircle(p,r*.75,Paint()..color=const Color(0xff9a5c2e));
      canvas.drawCircle(p,r*.29,Paint()..color=Colors.white);
    }
    final files=floor.attachments;
    for(final f in faces){
      final room=_metaFor(f);
      if(room!=null&&(room.photoPaths.isNotEmpty||room.notes.trim().isNotEmpty)){
        dot(_q(f.centroid)-Offset(0,4*r));
      }
    }
    if(files.isEmpty)return;
    for(final p in floor.electricalPoints){
      if(files.containsKey('point:${p.id}'))dot(origin+Offset(p.xMm,p.yMm)*mmToPx);
    }
    for(final run in floor.serviceRuns){
      if(files.containsKey('run:${run.id}')&&run.points.isNotEmpty){
        final p=run.points[run.points.length~/2];
        dot(origin+Offset(p.xMm,p.yMm)*mmToPx);
      }
    }
    final net=floor.electricalNetwork;
    if(net!=null)for(final c in net.cables){
      if(!files.containsKey('cable:${c.id}'))continue;
      final path=net.routes3d.where((p)=>p.id==c.route3dId).firstOrNull;
      if(path==null||path.vertices.isEmpty)continue;
      final p=path.vertices[path.vertices.length~/2];
      dot(origin+Offset(p.xMm,p.yMm)*mmToPx);
    }
    for(final meta in floor.roomMetas){
      for(final p in meta.ceiling.zones){
        if(files.containsKey('zone:${p.id}'))dot(origin+Offset(p.xMm,p.yMm)*mmToPx);
      }
    }
    for(final o in floor.planObjects){
      if(files.containsKey('object:${o.id}')&&_objectVisible(o))dot(origin+Offset(o.xMm,o.yMm)*mmToPx);
    }
    for(final n in floor.nodes){
      if(files.containsKey('node:${n.id}'))dot(_p(n));
    }
    for(final w in floor.walls){
      final a=floor.nodeById(w.startNodeId),b=floor.nodeById(w.endNodeId);
      if(a==null||b==null)continue;
      final v=_p(b)-_p(a);
      if(files.containsKey('wall:${w.id}'))dot(_p(a)+v*.5);
      if(v.distance<.001)continue;
      for(final o in w.openings){
        if(files.containsKey('opening:${o.id}'))dot(_p(a)+v*((o.offsetFromStartMm+o.widthMm/2)*mmToPx/v.distance));
      }
    }
  }

  void _highlight(Canvas canvas, List<RoomFace> faces) {
    final active = focus;
    if (active == null) return;
    final unit = 1 / math.max(.001, zoom);
    if (active.object != null) {
      final item = floor.planObjects.where((o) => o.id == active.object).firstOrNull;
      if (item != null && _objectVisible(item)) {
        CadHighlight.furniture(canvas, origin + Offset(item.xMm, item.yMm) * mmToPx,
            item.widthMm * mmToPx, item.depthMm * mmToPx, item.rotationDeg, unit: unit);
      }
    } else if (active.room != null) {
      final face = faces.where((f) => f.key == active.room).firstOrNull;
      if (face != null) CadHighlight.shape(canvas, _roomPath(face), room: true, unit: unit);
    } else if (active.wall != null) {
      final wall = floor.wallById(active.wall!);
      if (wall == null || wall.isCurved ||
          !visibleLayers.contains(wall.demolition ? ProjectLayer.demolition : wall.projectLayer)) return;
      final a = floor.nodeById(wall.startNodeId), b = floor.nodeById(wall.endNodeId);
      if (a == null || b == null) return;
      if (active.opening == null) {
        if (visibleCategories.contains(PlanDisplayLayer.walls)) {
          CadHighlight.span(canvas, _p(a), _p(b), unit);
        }
        return;
      }
      if (!visibleCategories.contains(PlanDisplayLayer.openings)) return;
      final o = wall.openings.where((o) => o.id == active.opening).firstOrNull;
      final length = floor.wallLengthMm(wall);
      if (o == null || length <= 0) return;
      Offset at(double mm) => _p(a) + (_p(b) - _p(a)) * (mm / length).clamp(0.0, 1.0).toDouble();
      CadHighlight.span(canvas, at(o.offsetFromStartMm), at(o.offsetFromStartMm + o.widthMm),
          unit, halfWidth: wall.thicknessMm * mmToPx / 2);
    }
  }

  void _openingPass(Canvas canvas, List<RoomFace> faces) {
    // Do this after the entire wall union so later adjacent walls cannot
    // paint over a door at a junction. Construction stage filters still
    // apply; the independent wall visibility switch does not remove floors.
    for (final wall in floor.walls) {
      final layer =
          wall.demolition ? ProjectLayer.demolition : wall.projectLayer;
      if (!visibleLayers.contains(layer) || wall.isCurved) continue;
      final a = floor.nodeById(wall.startNodeId);
      final b = floor.nodeById(wall.endNodeId);
      if (a == null || b == null) continue;
      _openings(
        canvas, wall, _p(a), _p(b),
        math.max(3.8, wall.thicknessMm * mmToPx), faces,
      );
    }
  }

  Color _doorFinishColor(RoomFace? face, Color fallback) {
    if(blueprint)return const Color(0xfff8f3eb);
    if (face == null) return fallback;
    final meta = _metaFor(face);
    final material = MaterialCatalog.byId(
      (meta?.materials ?? RoomMaterialSettings()).floorMaterialId,
    );
    return Color.lerp(material.color, const Color(0xFF11181B), .16)!;
  }

  void _doorwayQuad(
    Canvas canvas,
    Offset a,
    Offset b,
    Offset normal,
    double from,
    double to,
    Color color, {
    RoomFace? face,
  }) {
    final path = Path()
      ..moveTo((a + normal * from).dx, (a + normal * from).dy)
      ..lineTo((b + normal * from).dx, (b + normal * from).dy)
      ..lineTo((b + normal * to).dx, (b + normal * to).dy)
      ..lineTo((a + normal * to).dx, (a + normal * to).dy)
      ..close();
    canvas.save();
    canvas.clipPath(path);
    canvas.drawPath(path, Paint()..color = color);
    if (face != null) {
      // Repaint the *same procedural flooring* (planks, tiles, grout) through
      // the door, using the neighboring room's existing pattern anchor.
      // A flat rectangle here looked like a broken board at every opening.
      final settings = _metaFor(face)?.materials ?? RoomMaterialSettings();
      final preset = MaterialCatalog.byId(settings.floorMaterialId);
      if(blueprint){
        if(visibleCategories.contains(PlanDisplayLayer.floorFinishes))_ivoryJoints(canvas,face,settings);
      }else _drawFinish(canvas, _finishRenderBounds(face, settings), settings, preset, face);
    }
    canvas.restore();
  }

  void _openingMeasurements(
    Canvas canvas,
    PlanWall wall,
    Offset wallStart,
    Offset wallEnd,
    Offset jambStart,
    Offset jambEnd,
    Offset normal,
  ) {
    final axis = wallEnd - wallStart;
    final length = axis.distance;
    if (length < 1) return;
    final tangent = axis / length;
    final invZoom = 1.0 / math.max(0.28, zoom);
    final beginMm = (jambStart - wallStart).distance / mmToPx;
    final endMm = (jambEnd - wallStart).distance / mmToPx;
    final wallLengthMm = length / mmToPx;

    // A long construction wall can contain a T-junction. Measure from
    // the nearest structural corner/junction, not from a remote endpoint.
    final junctionsMm = <double>[0.0, wallLengthMm];
    for (final node in floor.nodes) {
      if (node.id == wall.startNodeId || node.id == wall.endNodeId ||
          floor.nodeDegree(node.id) < 2) continue;
      final point = _p(node) - wallStart;
      final alongPx = point.dx * tangent.dx + point.dy * tangent.dy;
      final awayPx = (point.dx * tangent.dy - point.dy * tangent.dx).abs();
      if (awayPx > math.max(1.5, mmToPx * 15) ||
          alongPx < 0 || alongPx > length) continue;
      junctionsMm.add(alongPx / mmToPx);
    }
    final previous = junctionsMm
        .where((at) => at <= beginMm + .01).reduce(math.max);
    final next = junctionsMm
        .where((at) => at >= endMm - .01).reduce(math.min);
    Offset atMm(double value) => wallStart + tangent * (value * mmToPx);

    final values = <({Offset from, Offset to, double mm})>[
      (from: atMm(previous), to: jambStart, mm: beginMm - previous),
      (from: jambEnd, to: atMm(next), mm: next - endMm),
    ];
    final line = Paint()
      ..color = blueprint ? const Color(0x99624c3b) : const Color(0xFF9FC5D2).withValues(alpha: .62)
      ..strokeWidth = .65 * invZoom;
    for (final run in values) {
      if (run.mm < 20 || (run.to - run.from).distance * zoom < 65) continue;
      final a = run.from - normal *
          (wall.thicknessMm * mmToPx / 2 + 11 * invZoom);
      final b = run.to - normal *
          (wall.thicknessMm * mmToPx / 2 + 11 * invZoom);
      canvas.drawLine(a, b, line);
      canvas.drawLine(a - normal * (2 * invZoom),
          a + normal * (2 * invZoom), line);
      canvas.drawLine(b - normal * (2 * invZoom),
          b + normal * (2 * invZoom), line);
      final label = TextPainter(
        text: TextSpan(
          text: '${run.mm.round()}',
          style: TextStyle(color: blueprint ? const Color(0xff774222) : const Color(0xFFC0D3D7),
            fontSize: 9 * invZoom, fontWeight: FontWeight.w500),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout();
      final mid = (a + b) / 2;
      label.paint(canvas, mid -
          Offset(label.width / 2, label.height + 2 * invZoom));
    }
  }

  void _openings(
    Canvas canvas,
    PlanWall wall,
    Offset a,
    Offset b,
    double wallWidth,
    List<RoomFace> faces,
  ) {
    final length = floor.wallLengthMm(wall);
    if (length <= 0) return;
    final vector = b - a;
    if (vector.distance < 1) return;
    final unit = vector / vector.distance;
    final normal = Offset(-unit.dy, unit.dx);

    for (final opening in wall.openings) {
      final startT = (opening.offsetFromStartMm / length).clamp(0.0, 1.0);
      final endT = ((opening.offsetFromStartMm + opening.widthMm) / length)
          .clamp(0.0, 1.0);
      final p1 = a + vector * startT;
      final p2 = a + vector * endT;
      // The old code erased the wall using the dark canvas background,
      // leaving a black bar through every doorway. A cut must instead be
      // painted with the neighboring room's finish.
      final left = p1 - unit * 1.4;
      final right = p2 + unit * 1.4;
      final half = wallWidth / 2 + 2.4;
      if (showOpeningDimensions && (focus == null || (focus!.all && focus!.opening == null) ||
          (focus!.wall == wall.id && focus!.opening == opening.id))) {
        _openingMeasurements(canvas, wall, a, b, p1, p2, normal);
      }
      if (opening.type == OpeningType.window) {
        // The frame profile is wholly inside the wall thickness, rather
        // than the old cut rectangle extending 2.4 px beyond both faces.
        final frameHalf = math.max(1.0, wallWidth / 2 - 1.0);
        _doorwayQuad(
          canvas, p1, p2, normal, -frameHalf, frameHalf,
          const Color(0xFFE4E7E1),
        );
        // A slim architectural frame and two panes replace the oversized
        // blue strokes. All profiles remain inside the physical wall cut.
        final profileHalf = math.min(frameHalf, 45 * mmToPx);
        final frame = Paint()
          ..color = const Color(0xFF687675)
          ..strokeWidth = math.max(.8, 18 * mmToPx)
          ..strokeCap = StrokeCap.butt;
        _doorwayQuad(
          canvas, p1, p2, normal, -profileHalf, profileHalf,
          const Color(0xFFC8DAD8),
        );
        canvas.drawLine(
          p1 + normal * profileHalf,
          p2 + normal * profileHalf,
          frame,
        );
        canvas.drawLine(
          p1 - normal * profileHalf,
          p2 - normal * profileHalf,
          frame,
        );
        // A fixed centre mullion on every opening made even narrow 500-mm
        // windows look like two tiny panes. Match the sash layout to real
        // opening width: single up to 900 mm, multiple on wider openings.
        final sashCount = opening.sashCount;
        for (var i = 0; i <= sashCount; i++) {
          final t = i / sashCount;
          final at = Offset.lerp(p1, p2, t)!;
          canvas.drawLine(
            at - normal * profileHalf,
            at + normal * profileHalf,
            frame,
          );
        }
        canvas.drawLine(
          p1, p2,
          Paint()
            ..color = const Color(0xFFF3F6F1)
            ..strokeWidth = .7,
        );
        continue;
      }

      final adjacent = DoorwayFloorService.roomsByDoor(
        floor, wall, opening, faces,
      );
      final positive = _doorFinishColor(
        adjacent.positive, const Color(0xFFB9B8AE),
      );
      final negative = _doorFinishColor(adjacent.negative, positive);
      final joined = DoorwayFloorService.continuous(
        floor, adjacent.positive, adjacent.negative,
      );
      final split = DoorwayFloorService.jointFromWallAxisMm(
        wall, opening,
      ) * mmToPx;
      // The joint lies 20 mm *inside the doorway* measured from the
      // swing-side wall face, never outside the opening in the room.
      final low = math.min(-half, split - 1);
      final high = math.max(half, split + 1);
      if (joined) {
        final intoPositive = DoorwayFloorService.opensToPositiveSide(
          opening.doorSwing,
        );
        _doorwayQuad(
          canvas, left, right, normal, low, high,
          intoPositive ? negative : positive,
          face: intoPositive ? adjacent.negative : adjacent.positive,
        );
      } else {
        final cut = split.clamp(low, high).toDouble();
        _doorwayQuad(canvas, left, right, normal, low, cut, negative,
            face: adjacent.negative);
        _doorwayQuad(canvas, left, right, normal, cut, high, positive,
            face: adjacent.positive);
        canvas.drawLine(
          left + normal * cut,
          right + normal * cut,
          Paint()
            ..color = const Color(0xFFD3CBC0)
            ..strokeWidth = 1.0,
        );
      }

      if(opening.construction==DoorConstruction.arch){
        canvas.drawLine(p1,p2,Paint()..color=const Color(0xffcc9966)..strokeWidth=1.5);
        for(final end in [p1,p2])canvas.drawCircle(end,2,Paint()..color=const Color(0xffcc9966));
        continue;
      }
      if(opening.construction==DoorConstruction.passage)continue;
      final isRight = opening.doorSwing == DoorSwing.rightIn ||
          opening.doorSwing == DoorSwing.rightOut;
      final hinge = isRight ? p2 : p1;
      final closed = isRight ? -unit : unit;
      final side = DoorwayFloorService.opensToPositiveSide(
        opening.doorSwing,
      ) ? 1.0 : -1.0;
      final widthPx = (p2 - p1).distance;
      final kind=opening.construction;
      if(kind==DoorConstruction.sliding||kind==DoorConstruction.pocket||kind==DoorConstruction.pair){
        final ink=Paint()..color=const Color(0xffaf7949)..strokeWidth=math.max(1.2,38*mmToPx);
        if(kind==DoorConstruction.pair){
          for(final edge in [p1,p2]){
            final end=edge+normal*(widthPx*.5*side);
            canvas.drawLine(edge,end,ink);
            canvas.drawPath(Path()..moveTo(end.dx,end.dy)..arcToPoint((p1+p2)*.5,radius:Radius.circular(widthPx*.5),
              clockwise:(edge==p2)==(side>0)),Paint()..color=ink.color..style=PaintingStyle.stroke..strokeWidth=.8);
          }
        }else{
          final shift=unit*(widthPx*(isRight ? .55:-.55))+normal*(kind==DoorConstruction.pocket?0.0:side*(half+ink.strokeWidth));
          canvas.drawLine(p1+shift,p2+shift,ink);
        }
        continue;
      }
      final leaf = hinge + normal * widthPx * side;
      // Door casing and leaf have physical thickness, independent of the
      // swing arc. Previously a single white line disappeared on pale floors.
      final casing = math.max(1.2, 52 * mmToPx);
      for (final jamb in [p1, p2]) {
        canvas.drawLine(
          jamb - normal * wallWidth / 2,
          jamb + normal * wallWidth / 2,
          Paint()
            ..color = const Color(0xFF71736D)
            ..strokeWidth = casing + .8,
        );
        canvas.drawLine(
          jamb - normal * wallWidth / 2,
          jamb + normal * wallWidth / 2,
          Paint()
            ..color = const Color(0xFFE8E3D8)
            ..strokeWidth = casing,
        );
      }
      final halfLeaf = math.max(.6, 36 * mmToPx / 2);
      final leafBody = Path()
        ..moveTo((hinge - unit * halfLeaf).dx,
            (hinge - unit * halfLeaf).dy)
        ..lineTo((leaf - unit * halfLeaf).dx,
            (leaf - unit * halfLeaf).dy)
        ..lineTo((leaf + unit * halfLeaf).dx,
            (leaf + unit * halfLeaf).dy)
        ..lineTo((hinge + unit * halfLeaf).dx,
            (hinge + unit * halfLeaf).dy)
        ..close();
      canvas.drawPath(leafBody, Paint()..color = const Color(0xFFDDD3BF));
      canvas.drawPath(
        leafBody,
        Paint()
          ..color = const Color(0xFF77776D)
          ..style = PaintingStyle.stroke
          ..strokeWidth = .7,
      );
      if (widthPx > 35) {
        final handle = hinge + normal * widthPx * side * .88;
        canvas.drawLine(
          handle, handle + closed * math.max(2, 65 * mmToPx),
          Paint()
            ..color = const Color(0xFF5D6866)
            ..strokeWidth = math.max(.8, 12 * mmToPx)
            ..strokeCap = StrokeCap.round,
        );
      }
      final paint = Paint()
        ..color = const Color(0xFF747A72).withValues(alpha: .62)
        ..style = PaintingStyle.stroke
        ..strokeWidth = .65;
      final closedAngle = math.atan2(closed.dy, closed.dx);
      final openAngle = math.atan2(normal.dy * side, normal.dx * side);
      var sweep = openAngle - closedAngle;
      while (sweep > math.pi) { sweep -= 2 * math.pi; }
      while (sweep < -math.pi) { sweep += 2 * math.pi; }
      canvas.drawArc(
        Rect.fromCircle(center: hinge, radius: widthPx),
        closedAngle, sweep, false, paint,
      );
    }
  }

  bool _objectVisible(PlanObject object) {
    final category = switch (object.type) {
      PlanObjectType.furniture => PlanDisplayLayer.furniture,
      PlanObjectType.sanitary ||
      PlanObjectType.waterPoint ||
      PlanObjectType.drainPoint => PlanDisplayLayer.sanitary,
      PlanObjectType.radiator => PlanDisplayLayer.engineering,
      PlanObjectType.lighting => PlanDisplayLayer.electrical,
      _ => PlanDisplayLayer.structures,
    };
    return visibleCategories.contains(category) &&
        visibleLayers.contains(object.layer) &&
        (object.elevationMm <= 2300 || object.catalogId.startsWith('architecture.'));
  }

  List<Rect> _roomLabelObstacles(){
    final rectangles=<Rect>[];
    if(!projectionOverlay){
      for(final object in floor.planObjects.where(_objectVisible)){
        final angle=object.rotationDeg*math.pi/180;
        final c=math.cos(angle).abs(),sin=math.sin(angle).abs();
        final width=object.widthMm*mmToPx,depth=object.depthMm*mmToPx;
        rectangles.add(Rect.fromCenter(
          center:origin+Offset(object.xMm*mmToPx,object.yMm*mmToPx),
          width:c*width+sin*depth,height:sin*width+c*depth,
        ));
      }
    }
    if(visibleCategories.contains(PlanDisplayLayer.electrical)){
      for(final p in floor.electricalPoints){
        rectangles.add(Rect.fromCircle(
          center:origin+Offset(p.xMm*mmToPx,p.yMm*mmToPx),radius:5));
      }
    }
    return rectangles;
  }

  void _objects(Canvas canvas) {
    // Physical top-view layering: rugs behind everything, seats and
    // chair legs below raised tabletops, and tables/counters in front.
    // Stable user order is preserved within each layer, with no JSON changes.
    final ordered = PlanObjectPaintOrder.ordered(floor.planObjects);
    for (final object in ordered) {
      if (!_objectVisible(object)) continue;
      final center = origin + Offset(object.xMm * mmToPx, object.yMm * mmToPx);
      if(object.catalogId=='architecture.1'){
        canvas.drawCircle(center,object.widthMm*mmToPx/2,Paint()..color=const Color(0xff665f58));
        canvas.drawCircle(center,object.widthMm*mmToPx/2,Paint()..color=const Color(0xffeccaa5)..style=PaintingStyle.stroke);
        continue;
      }
      // Paint only one representation per object, in the same draw pass.
      // Room names and dimension chains must remain above furniture artwork.
      if (drawTopView?.call(canvas, object, center, mmToPx) == true) {
        continue;
      }
      // Raster silhouettes get their cached alpha shadow in V3. Draw the
      // lighter geometric fallback only when no raster was available.
      if (showDepth) {
        CadContactShadowPainter.drawObject(
          canvas, object, center: center, mmToPx: mmToPx);
      }
      TopViewObjectRenderer.draw(
        canvas,
        object,
        center: center,
        mmToPx: mmToPx,
      );
    }
  }

  // Draw simple, coordinate-accurate 2D schematic overlays for engineering.
  // They use the same floor coordinates as the production plan and do not
  // change or persist anything in the project.
  void _electrical(Canvas canvas) {
    final pointById = <String, ElectricalPoint>{
      for (final point in floor.electricalPoints) point.id: point,
    };
    final line = Paint()
      ..color = const Color(0xFFEDBD70).withValues(alpha: .8)
      ..strokeWidth = 1.5;
    for (final run in floor.electricalRuns) {
      final a = pointById[run.startPointId];
      final b = pointById[run.endPointId];
      if (a == null || b == null) continue;
      canvas.drawLine(
        _q(math.Point<double>(a.xMm, a.yMm)),
        _q(math.Point<double>(b.xMm, b.yMm)),
        line,
      );
    }
    for (final point in floor.electricalPoints) {
      final center = _q(math.Point<double>(point.xMm, point.yMm));
      canvas.drawCircle(center, 5, Paint()..color = const Color(0xFF0B2227));
      canvas.drawCircle(center, 4, Paint()
        ..color = const Color(0xFFEDBD70)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8);
    }
  }

  void _services(Canvas canvas) {
    final colors = <ServiceRunType, Color>{
      ServiceRunType.coldWater: const Color(0xFF39A7F7),
      ServiceRunType.hotWater: const Color(0xFFF56860),
      ServiceRunType.drain: const Color(0xFFB9BCC3),
      ServiceRunType.heating: const Color(0xFFF8AB59),
    };
    for (final run in floor.serviceRuns) {
      if (run.points.length < 2) continue;
      final path = Path();
      final first = run.points.first;
      final start = _q(math.Point<double>(first.xMm, first.yMm));
      path.moveTo(start.dx, start.dy);
      for (final vertex in run.points.skip(1)) {
        final p = _q(math.Point<double>(vertex.xMm, vertex.yMm));
        path.lineTo(p.dx, p.dy);
      }
      canvas.drawPath(path, Paint()
        ..color = colors[run.type] ?? const Color(0xFFB9BCC3)
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round);
    }
  }

  void _collisionOverlay(Canvas canvas) {
    if (collisionKinds.contains(PlanCollisionKind.doorClearance)) {
      // Quietly show where each leaf sweeps. Actual obstructions get a strong
      // orange warning marker below. This makes the collision zone tangible.
      final tint = const Color(0xFFF6B35B);
      for (final wall in floor.walls) {
        for (final opening in wall.openings) {
          if (opening.type != OpeningType.door) continue;
          final region = SpaceCheckService.doorSwingZone(floor, wall, opening);
          if (region.length < 3) continue;
          final start = _q(region.first);
          final path = Path()..moveTo(start.dx, start.dy);
          for (final p in region.skip(1)) {
            final point = _q(p);
            path.lineTo(point.dx, point.dy);
          }
          path.close();
          canvas.drawPath(path, Paint()
            ..color = tint.withValues(alpha: .055));
          canvas.drawPath(path, Paint()
            ..color = tint.withValues(alpha: .20)
            ..style = PaintingStyle.stroke
            ..strokeWidth = .65);
        }
      }
    }
    for (final issue in PlanCollisionService.inspect(floor)) {
      if (!collisionKinds.contains(issue.kind)) continue;
      final center = _q(issue.position);
      final paint = Paint()
        ..color = issue.kind == PlanCollisionKind.doorClearance
            ? const Color(0xFFF6B35B)
            : const Color(0xFFEF5350);
      canvas.drawCircle(center, 9, Paint()
        ..color = const Color(0xFF0C1B20).withValues(alpha: .95));
      canvas.drawCircle(center, 7.5, paint);
      final text = TextPainter(
        text: const TextSpan(
          text: '!',
          style: TextStyle(
            color: Colors.white, fontSize: 10, fontWeight: FontWeight.w900,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      text.paint(canvas, center - Offset(text.width / 2, text.height / 2));
    }
  }

  void _roomLabels(Canvas canvas, List<RoomFace> faces, CadDimensionLayout layout) {
    final obstacles=blueprint?_roomLabelObstacles():const <Rect>[];
    for (final face in faces) {
      final meta = _metaFor(face);
      final center = _q(face.centroid);
      final title = meta?.name.isNotEmpty == true ? meta!.name : 'Помещение';
      if(blueprint){
        final path=_roomPath(face);
        final label=CadRoomLabel.place(layout,path,center,title,
          '${face.areaM2.toStringAsFixed(1)} м²',
          contour:face.innerPolygon.map(_q).toList(),avoid:obstacles);
        if(label!=null){
          canvas.save();
          canvas.clipPath(path);
          label.paint(canvas);
          canvas.restore();
          label.dispose();
        }
        continue;
      }
      final painter = TextPainter(
        text: TextSpan(
          children: [
            TextSpan(
              text: '$title\n',
              style: const TextStyle(
                color: Color(0xFF1A1D1F),
                fontSize: 9.2,
                fontWeight: FontWeight.w700,
                height: 1.12,
              ),
            ),
            TextSpan(
              text: '${face.areaM2.toStringAsFixed(1)} м²',
              style: const TextStyle(
                color: Color(0xFF2D3032),
                fontSize: 7.6,
                fontWeight: FontWeight.w600,
                height: 1.1,
              ),
            ),
          ],
        ),
        textAlign: TextAlign.center,
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: 90);

      final box = Rect.fromCenter(
        center: center,
        width: painter.width + 11,
        height: painter.height + 7,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(2.5)),
        Paint()..color = const Color(0xFFF0ECE4).withValues(alpha: .90),
      );
      painter.paint(
        canvas,
        Offset(center.dx - painter.width / 2, center.dy - painter.height / 2),
      );
    }
  }

  /// Native room size chain. Each line starts and ends at intersections of
  /// real room-side wall faces, including unequal-thickness inner corners.
  /// A split host wall forms one uninterrupted dimension if its inner face
  /// remains collinear across the T-junction.
  void _innerDimensions(Canvas canvas, List<RoomFace> faces, CadDimensionLayout layout) {
    // CAD world stays in millimetres, but dimension labels and witness lines
    // occupy constant screen space as zoom changes.
    final invZoom = layout.unit;
    final linePaint = Paint()
      ..color = blueprint ? const Color(0x98675b50) : const Color(0xFFC9AE88).withValues(alpha: .48)
      ..strokeWidth = .48 * invZoom;
    final capPaint = Paint()
      ..color = blueprint ? const Color(0xff675b50) : const Color(0xFFC9AE88).withValues(alpha:.60)
      ..strokeWidth = .52 * invZoom;
    void line(Offset from,Offset to,Paint paint){
      canvas.drawLine(from,to,paint);
      if(blueprint)layout.protectRoomLine(from,to);
    }
    if (focus != null && !focus!.hasDimensions) return;
    final byKey = {for (final face in faces) face.key: face};
    for (final dimension in RoomInteriorDimensionsService.forFloor(
      floor, faces: faces,
    )) {
      if (focus != null && !focus!.includes(dimension, byKey[dimension.faceKey]!, mmToPx * zoom)) continue;
      final a = _q(dimension.start);
      final b = _q(dimension.end);
      final vector = b - a;
      if (vector.distance < 1e-8 || (!blueprint && vector.distance * zoom < 54)) continue;

      final tangent = vector / vector.distance;
      // The half-edge traversal keeps the room on its right in screen
      // coordinates; therefore this offset remains on the room side.
      final roomNormal = Offset(-tangent.dy, tangent.dx);
      final marginPx = (blueprint?11.0:10.0)*invZoom;
      final inset = roomNormal * marginPx;
      final p1 = a + inset;
      final p2 = b + inset;

      // Witnesses originate at actual inside corners. The short offset line
      // is only a label/readability aid; its ends are not axis points.
      line(a + roomNormal * (2.5 * invZoom), p1 + roomNormal * (2.0 * invZoom), linePaint);
      line(b + roomNormal * (2.5 * invZoom), p2 + roomNormal * (2.0 * invZoom), linePaint);
      line(p1, p2, linePaint);
      line(
        p1 - roomNormal * (3 * invZoom),
        p1 + roomNormal * (3 * invZoom),
        capPaint,
      );
      line(
        p2 - roomNormal * (3 * invZoom),
        p2 + roomNormal * (3 * invZoom),
        capPaint,
      );

      // Distance is calculated in millimetres from the offset polygon and
      // rounded only for display. Saved CAD geometry retains full precision.
      if (!blueprint && vector.distance * zoom < 70) continue;
      final slot=blueprint?layout.place(a,b,dimension.lengthMm.round()):null;
      if (blueprint && slot == null) continue;
      if (slot != null && ((slot.center - (a+b)/2).dx*roomNormal.dx +
          (slot.center - (a+b)/2).dy*roomNormal.dy - marginPx).abs() > invZoom) {
        final anchor = (a+b)/2;
        line(anchor, slot.center, capPaint);
        canvas.drawCircle(anchor, 1.6*invZoom, capPaint);
      }
      final text = TextPainter(
        text: TextSpan(
          text: '${dimension.lengthMm.round()}',
          style: TextStyle(
            color: blueprint ? const Color(0xff302a26) : const Color(0xFFF9DEB9),
            fontSize: (blueprint?11.0:10.0)*invZoom,
            fontWeight: FontWeight.w600,
          ),
        ),
        maxLines: 1,
        textDirection: TextDirection.ltr,
      )..layout();

      final center = slot?.center ?? (p1+p2)/2;
      final bg = slot ?? Rect.fromCenter(
        center: center,
        width: text.width + 7 * invZoom,
        height: text.height + 3 * invZoom,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bg, Radius.circular(2 * invZoom)),
        Paint()..color = blueprint ? const Color(0xfffffdf8) : const Color(0xFF312C27).withValues(alpha:.94),
      );
      text.paint(
        canvas,
        center - Offset(text.width / 2, text.height / 2),
      );
    }
  }

  void _controlDimensions(Canvas canvas) {
    final invZoom = 1.0 / math.max(.28, zoom);
    for (final measure in floor.measures) {
      // A recorded inner-face size and a structural axis size are different
      // types of measurements. Do not show one under the other's filter.
      if (measure.isInterior &&
          !visibleCategories.contains(PlanDisplayLayer.dimensions)) continue;
      if (!measure.isInterior &&
          !visibleCategories.contains(PlanDisplayLayer.axisDimensions)) continue;
      final startNode = floor.nodeById(measure.startNodeId);
      final endNode = floor.nodeById(measure.endNodeId);
      if (startNode == null || endNode == null) continue;
      final p1 = measure.interiorStart ??
          math.Point<double>(startNode.xMm, startNode.yMm);
      final p2 = measure.interiorEnd ??
          math.Point<double>(endNode.xMm, endNode.yMm);
      final a = _q(p1), b = _q(p2);
      if ((b - a).distance * zoom < 58) continue;
      final colour = measure.isInterior
          ? const Color(0xFF247EA0)
          : const Color(0xFFDAAC4B);
      final paint = Paint()
        ..color = colour
        ..strokeWidth = .8 * invZoom;
      canvas.drawLine(a, b, paint);
      canvas.drawCircle(a, 2.3 * invZoom, Paint()..color = colour);
      canvas.drawCircle(b, 2.3 * invZoom, Paint()..color = colour);
      final text = TextPainter(
        text: TextSpan(
          text: 'контр. ${measure.measuredMm.round()}',
          style: TextStyle(
            color: const Color(0xFF14252D),
            fontSize: 9 * invZoom,
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final mid = (a + b) / 2;
      final panel = Rect.fromCenter(
        center: mid, width: text.width + 8 * invZoom,
        height: text.height + 4 * invZoom,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(panel, Radius.circular(2 * invZoom)),
        Paint()..color = const Color(0xFFEEF4F5),
      );
      text.paint(
        canvas,
        mid - Offset(text.width / 2, text.height / 2),
      );
    }
  }

  void _outerDimensions(Canvas canvas) {
    final invZoom = 1.0 / math.max(.28, zoom);
    for (final wall in floor.walls) {
      if (wall.type != WallType.exterior || wall.isCurved) continue;
      final a = floor.nodeById(wall.startNodeId);
      final b = floor.nodeById(wall.endNodeId);
      if (a == null || b == null) continue;
      final pa = _p(a);
      final pb = _p(b);
      final vector = pb - pa;
      if (vector.distance * zoom < 60) continue;
      final unit = vector / vector.distance;
      final normal = Offset(-unit.dy, unit.dx);
      final offset = 13.0 * invZoom + wall.thicknessMm * mmToPx / 2;
      final p1 = pa - normal * offset;
      final p2 = pb - normal * offset;
      final paint = Paint()
        ..color = const Color(0xFF96AAA9).withValues(alpha: .25)
        ..strokeWidth = .48 * invZoom;
      canvas.drawLine(p1, p2, paint);
      canvas.drawLine(p1 - normal * (3.5 * invZoom),
          p1 + normal * (3.5 * invZoom), paint);
      canvas.drawLine(p2 - normal * (3.5 * invZoom),
          p2 + normal * (3.5 * invZoom), paint);

      final text = TextPainter(
        text: TextSpan(
          text: '${floor.wallLengthMm(wall).round()}',
          style: TextStyle(
            color: const Color(0xFFF0F1ED),
            fontSize: 9 * invZoom,
            fontWeight: FontWeight.w500,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final mid = (p1 + p2) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(
            center: mid,
            width: text.width + 7 * invZoom,
            height: text.height + 3 * invZoom,
          ),
          Radius.circular(2 * invZoom),
        ),
        Paint()..color = const Color(0xFF344F56).withValues(alpha: .35),
      );
      text.paint(canvas, Offset(mid.dx - text.width / 2, mid.dy - text.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant CadPlanPainterV2 oldDelegate) =>
      oldDelegate.blueprint != blueprint ||
      oldDelegate.floor != floor ||
      oldDelegate.selectedWallId != selectedWallId ||
      oldDelegate.focus != focus ||
      oldDelegate.showGrid != showGrid ||
      oldDelegate.showDimensions != showDimensions ||
      oldDelegate.zoom != zoom ||
      oldDelegate.visibleLayers != visibleLayers ||
      oldDelegate.visibleCategories != visibleCategories ||
      oldDelegate.collisionKinds != collisionKinds;
}

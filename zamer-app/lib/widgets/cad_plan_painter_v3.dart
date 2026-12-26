import 'dart:async';

import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/plan_visibility_service.dart';
import '../services/imported_top_view_assets.dart';
import 'cad_plan_painter_v2.dart';

/// CAD renderer that paints either imported top-view art or the shared V2
/// fallback for each object, while keeping room labels and dimensions on top.
class CadPlanPainterV3 extends CustomPainter {
  CadPlanPainterV3({
    required this.floor,
    required this.mmToPx,
    required this.origin,
    this.selectedWallId,
    this.showGrid = true,
    this.showDimensions = true,
    this.zoom = 1.0,
    this.showOpeningDimensions = false,
    this.showDepth = true,
    this.blueprint = false,
    this.projectionOverlay = false,
    Set<ProjectLayer>? visibleLayers,
    Set<PlanDisplayLayer>? visibleCategories,
    Set<PlanCollisionKind>? collisionKinds,
  }) : visibleLayers = visibleLayers ?? ProjectLayer.values.toSet(),
       visibleCategories = (visibleCategories ?? (PlanDisplayLayer.values.toSet()
         ..remove(PlanDisplayLayer.axisDimensions))).difference({
           if(blueprint) PlanDisplayLayer.floorFinishes,
         }),
       collisionKinds = collisionKinds ?? <PlanCollisionKind>{},
       super(repaint: ImportedTopViewAssets.instance) {
    unawaited(ImportedTopViewAssets.instance.ensureLoaded());
  }

  final FloorPlan floor;
  final double mmToPx;
  final Offset origin;
  final String? selectedWallId;
  final bool showGrid;
  final bool showDimensions;
  final double zoom;
  final bool showOpeningDimensions;
  final bool showDepth;
  final bool blueprint;
  final bool projectionOverlay;
  final Set<ProjectLayer> visibleLayers;
  final Set<PlanDisplayLayer> visibleCategories;
  final Set<PlanCollisionKind> collisionKinds;

  @override
  void paint(Canvas canvas, Size size) {
    CadPlanPainterV2(
      floor: floor,
      mmToPx: mmToPx,
      origin: origin,
      selectedWallId: selectedWallId,
      showGrid: showGrid,
      showDimensions: showDimensions,
      zoom: zoom,
      showOpeningDimensions: showOpeningDimensions,
      blueprint: blueprint,
      showDepth: showDepth && !blueprint,
      projectionOverlay: projectionOverlay,
      visibleLayers: visibleLayers,
      visibleCategories: visibleCategories,
      collisionKinds: collisionKinds,
      drawTopView: _drawImportedObject,
    ).paint(canvas, size);
  }

  /// Draw the imported top view in the *normal* object pass. Previously the
  /// raster was drawn as a second pass over labels and dimensions, leaving
  /// duplicate line art under the image. Missing assets use V2 vector symbols.
  bool _drawImportedObject(
    Canvas canvas,
    PlanObject object,
    Offset center,
    double mmToPx,
  ) {
    if (blueprint) {
      final w=object.widthMm*mmToPx, h=object.depthMm*mmToPx;
      final bounds=Rect.fromCenter(center:Offset.zero,width:w,height:h);
      final stroke=Paint()..color=const Color(0xff978c80)
        ..style=PaintingStyle.stroke..strokeWidth=1/zoom.clamp(.35,6.0);
      canvas.save();
      canvas.translate(center.dx,center.dy);
      canvas.rotate(object.rotationDeg*3.141592653589793/180);
      final path=RRect.fromRectAndRadius(bounds,const Radius.circular(2));
      canvas.drawRRect(path.shift(const Offset(1,2)),Paint()..color=const Color(0x235d4831));
      canvas.drawRRect(path,Paint()..shader=const LinearGradient(
        begin:Alignment.topLeft,end:Alignment.bottomRight,
        colors:[Color(0xfffffefa),Color(0xffe6ddd1)]).createShader(bounds));
      canvas.drawRRect(path,stroke);
      final label=(object.label+' '+object.catalogId).toLowerCase();
      void segment(double x,double y,double x2,double y2)=>canvas.drawLine(Offset(w*x,h*y),Offset(w*x2,h*y2),stroke);
      void box(double x,double y,double width,double height)=>canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromCenter(center:Offset(w*x,h*y),width:w*width,height:h*height),const Radius.circular(2)),stroke);
      if(label.contains('кроват')||label.contains('bed')){
        segment(-.5,-.17,.5,-.17);
        for(final x in [-.23,.23])box(x,-.34,.4,.21);
        segment(-.5,-.10,.5,-.10);
      }else if(label.contains('диван')||label.contains('sofa')){
        box(0,-.35,.96,.24);
        for(final x in [-.445,.445])box(x,.12,.1,.7);
        for(final x in [-.26,0.0,.26])box(x,.12,.25,.68);
      }else if(label.contains('шкаф')||label.contains('wardrobe')){
        segment(-.5,-.5,.5,.5);segment(-.5,.5,.5,-.5);
      }else if(object.type==PlanObjectType.sanitary){
        canvas.drawOval(bounds.deflate(w*.1),stroke);
      }else{
        segment(-.4,.36,.4,.36);
      }
      canvas.restore();
      return true;
    }
    final assets = ImportedTopViewAssets.instance;
    final raster = assets.planRasterForCatalog(object.catalogId);
    if (raster == null) return false;
    final width = object.widthMm * mmToPx;
    final depth = object.depthMm * mmToPx;
    if (width < 8 || depth < 8) return false;
    final destination = Rect.fromCenter(
      center: Offset.zero,
      width: raster.quarterTurn ? depth : width,
      height: raster.quarterTurn ? width : depth,
    );
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(
      (object.rotationDeg + (raster.quarterTurn ? 90 : 0)) *
          3.141592653589793 / 180,
    );
    if (showDepth && object.elevationMm <= 10) {
      assets.contactShadowForCatalog(object.catalogId)?.paint(canvas, destination);
    }
    canvas.drawImageRect(
      raster.image, raster.sourceRect, destination,
      Paint()..filterQuality = FilterQuality.high,
    );
    canvas.restore();
    return true;
  }

  @override
  bool shouldRepaint(covariant CadPlanPainterV3 oldDelegate) => true;
}

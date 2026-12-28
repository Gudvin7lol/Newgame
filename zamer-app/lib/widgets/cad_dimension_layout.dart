import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Both the painter and the hit tester traverse faces in the same order.
class CadDimensionLayout {
  CadDimensionLayout(double zoom) : unit = 1 / math.max(.001, zoom);
  final double unit;
  final _used = <Rect>[];
  final _roomOnlyObstacles = <Rect>[];
  void protectRoomLine(Offset from,Offset to) {
    _roomOnlyObstacles.add(Rect.fromPoints(from,to).inflate(unit));
  }
  bool available(Rect box) => !_used.any(box.inflate(2*unit).overlaps);

  Rect? place(Offset a, Offset b, int millimetres) {
    final v = b-a;
    if (v.distance < 1e-8 || millimetres <= 0) return null;
    final mid = (a+b)*.5;
    final normal = Offset(-v.dy, v.dx)*(unit/v.distance);
    final along = v*(unit/v.distance);
    final width = (10+millimetres.toString().length*6.8)*unit;
    Rect? reserve(Offset center) {
      final rect = Rect.fromCenter(center: center, width: width, height: 17*unit);
      if (!available(rect)) return null;
      _used.add(rect);
      return rect;
    }
    if (v.distance >= 70*unit) {
      for (final fraction in const [0.0,-.22,.22]) {
        final box = reserve(mid+normal*11+v*fraction);
        if (box != null) return box;
      }
    }
    // Leave room for a visible witness between a tiny step and its number.
    for (final offset in const [28.0,-28.0,49.0,-49.0,70.0,-70.0]) {
      for (final shift in const [0.0, 23.0, -23.0, 46.0, -46.0]) {
        final box = reserve(mid+normal*offset+along*shift);
        if (box != null) return box;
      }
    }
    return null;
  }

  /// Reject labels crossing a concavity even when the centroid is outside.
  /// Only room labels avoid object footprints; dimension placement and its
  /// matching hit tester retain their original ordering and candidates.
  Rect? roomSlot(Path room, Offset center, Size size, {
    List<Offset> contour = const [],
    List<Rect> avoid = const [],
  }) {
    final bounds = room.getBounds();
    if (bounds.width < size.width || bounds.height < size.height) return null;
    final obstacles = [...avoid,..._roomOnlyObstacles].where((r) => bounds.overlaps(r)).toList();
    Iterable<Offset> candidates() sync* {
      yield center;
      for (final x in const [.5,.3,.7,.15,.85]) {
        for (final y in const [.5,.3,.7,.15,.85]) {
          yield Offset(bounds.left+x*bounds.width, bounds.top+y*bounds.height);
        }
      }
      // A thin L-shaped arm can lie entirely outside the 15/85% grid.
      // Consider inset room/contour edges and free space beside obstacles.
      // Bound the search per axis to keep dense furnished plans responsive.
      List<double> stations(bool horizontal) {
        final low = horizontal ? bounds.left : bounds.top;
        final high = horizontal ? bounds.right : bounds.bottom;
        final half = (horizontal ? size.width : size.height)/2;
        final preferred = horizontal ? center.dx : center.dy;
        final min = low+half+.2*unit, max = high-half-.2*unit;
        if (min>max) return [(low+high)/2];
        final options = <double>{min,max,preferred.clamp(min,max).toDouble()};
        void add(double value) {
          if (value>=min && value<=max) options.add(value);
        }
        final vertices = contour.map((p) => horizontal ? p.dx : p.dy).toSet().toList()..sort();
        for (var i=0;i<vertices.length;i++) {
          final edge=vertices[i];
          add(edge-half-.2*unit);
          add(edge+half+.2*unit);
          if(i>0)add((edge+vertices[i-1])/2);
        }
        for(final r in [...obstacles,..._used.where((r)=>bounds.overlaps(r))]){
          add((horizontal?r.left:r.top)-half-2.2*unit);
          add((horizontal?r.right:r.bottom)+half+2.2*unit);
        }
        final nearest=options.toList()..sort((a,b)=>
            (a-preferred).abs().compareTo((b-preferred).abs()));
        return <double>{min,max,...nearest.take(22)}.toList();
      }
      final xs=stations(true),ys=stations(false);
      final adaptive=[for(final x in xs)for(final y in ys)Offset(x,y)];
      adaptive.sort((a,b)=>(a-center).distanceSquared.compareTo((b-center).distanceSquared));
      yield* adaptive;
    }
    for (final point in candidates()) {
      final rect = Rect.fromCenter(center:point,width:size.width,height:size.height);
      if (!available(rect) || !room.contains(point)) continue;
      if (obstacles.any(rect.inflate(2*unit).overlaps)) continue;
      if (![rect.topLeft, rect.topRight, rect.bottomLeft, rect.bottomRight].every(room.contains)) continue;
      if (Path.combine(PathOperation.difference, Path()..addRect(rect), room).computeMetrics().isNotEmpty) continue;
      _used.add(rect);
      return rect;
    }
    return null;
  }
}

/// One screen-sized white-CAD room label. A short name with area is preferred;
/// a compact name without area is only used when a two-line label cannot fit.
class CadRoomLabel {
  const CadRoomLabel(this.bounds, this.title, this.area, this.unit);
  final Rect bounds;
  final TextPainter title;
  final TextPainter? area;
  final double unit;

  static CadRoomLabel? place(CadDimensionLayout layout, Path room,
      Offset center, String name, String areaText, {
    List<Offset> contour = const [],
    List<Rect> avoid = const [],
  }) {
    final unit=layout.unit;
    final width=room.getBounds().width;
    final maxTextWidth=width-8*unit;
    if(maxTextWidth<22*unit)return null;
    TextPainter text(String value,double font,double maxWidth) => TextPainter(
      text:TextSpan(text:value,style:TextStyle(
          color:const Color(0xff302a26),fontSize:font*unit,
          fontWeight:FontWeight.w600)),
      maxLines:1,ellipsis:'…',textAlign:TextAlign.center,
      textDirection:TextDirection.ltr,
    )..layout(maxWidth:maxWidth);
    final widths=<double>{
      for(final screenWidth in [90.0,66.0,48.0,34.0,24.0,22.0])
        math.min(screenWidth*unit,maxTextWidth),
    };
    for(final showArea in [true,false]){
      for(final limit in widths){
        final title=text(name,10.5,limit);
        final area=showArea?text(areaText,8.5,maxTextWidth):null;
        // Never display the area as an ellipsis without its unit.
        if(area?.didExceedMaxLines==true){title.dispose();area!.dispose();continue;}
        final height=title.height+(area==null?0.0:area.height+unit)+4*unit;
        final size=Size(math.max(title.width,area?.width??0.0)+6*unit,height);
        final slot=layout.roomSlot(room,center,size,contour:contour,avoid:avoid);
        if(slot!=null)return CadRoomLabel(slot,title,area,unit);
        title.dispose();
        area?.dispose();
      }
    }
    return null;
  }

  void paint(Canvas canvas) {
    canvas.drawRRect(RRect.fromRectAndRadius(bounds,Radius.circular(3*unit)),
        Paint()..color=const Color(0xeefaf5ed));
    final y=bounds.top+2*unit;
    title.paint(canvas,Offset(bounds.center.dx-title.width/2,y));
    if(area case final text?){
      text.paint(canvas,Offset(bounds.center.dx-text.width/2,y+title.height+unit));
    }
  }

  void dispose(){
    title.dispose();
    area?.dispose();
  }
}

import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/plan_visibility_service.dart';
import 'package:zamer_app/services/precision_plan.dart';
import 'package:zamer_app/widgets/cad_dimension_layout.dart';
import 'package:zamer_app/widgets/cad_ivory_objects.dart';
import 'package:zamer_app/widgets/cad_plan_painter_v2.dart';

const _longName='Очень длинное название комнаты с рабочей зоной и гардеробной';
Path _path(List<Offset> points) => Path()..addPolygon(points,true);

void _inside(Rect label,Path room){
  expect([label.topLeft,label.topRight,label.bottomLeft,label.bottomRight]
      .every(room.contains),isTrue);
  expect(Path.combine(PathOperation.difference,Path()..addRect(label),room)
      .computeMetrics(),isEmpty);
}

Future<ByteData> _render(FloorPlan floor,{required bool labels,
    bool dimensions=true,bool furniture=true})async{
  final recorder=ui.PictureRecorder();
  final canvas=Canvas(recorder,const Rect.fromLTWH(0,0,500,400));
  CadPlanPainterV2(
    floor:floor,mmToPx:.1,origin:const Offset(30,30),zoom:1,
    blueprint:true,showDepth:false,showGrid:false,showDimensions:dimensions,
    visibleCategories:{
      PlanDisplayLayer.walls,
      if(furniture)PlanDisplayLayer.furniture,
      if(dimensions)PlanDisplayLayer.dimensions,
      if(labels)PlanDisplayLayer.roomLabels,
    },
    drawTopView:(canvas,object,center,scale){
      CadIvoryObjects.draw(canvas,object,center,scale,1);
      return true;
    },
  ).paint(canvas,const Size(500,400));
  final picture=recorder.endRecording();
  final image=await picture.toImage(500,400);
  picture.dispose();
  try{
    return (await image.toByteData(format:ui.ImageByteFormat.rawRgba))!;
  }finally{image.dispose();}
}
int _pixel(ByteData data,int x,int y)=>data.getUint32((y*500+x)*4);

void main(){
  test('thin L arms out of the old 15-percent grid still fit a clipped label',(){
    // Old candidates on a 240px bbox start at 36px on each axis,
    // outside both 18px arms even though a 14px label physically fits.
    final points=const [Offset.zero,Offset(240,0),Offset(240,18),
      Offset(18,18),Offset(18,240),Offset(0,240)];
    final room=_path(points);
    final slot=CadDimensionLayout(1).roomSlot(room,const Offset(85,85),
      const Size(14,14),contour:points);
    expect(slot,isNotNull);
    _inside(slot!,room);
  });

  test('long labels in a narrow concave room keep short name and area '
      'at several scales without crossing the room',(){
    for(final zoom in [.5,1.0,2.0]){
      final points=[for(final p in const [Offset.zero,Offset(600,0),
        Offset(600,65),Offset(65,65),Offset(65,600),Offset(0,600)])p/zoom];
      final room=_path(points);
      final layout=CadDimensionLayout(zoom);
      final label=CadRoomLabel.place(layout,room,Offset(180/zoom,180/zoom),
        _longName,'9.0 м²',contour:points);
      expect(label,isNotNull,reason:'zoom=$zoom');
      try{
        expect(label!.title.didExceedMaxLines,isTrue);
        expect(label.area,isNotNull,reason:'keep area whenever a two-line tag fits');
        expect(label.area!.didExceedMaxLines,isFalse);
        _inside(label.bounds,room);
        expect(label.bounds.width*zoom,lessThan(100));
      }finally{label?.dispose();}
    }
  });

  test('compact name stays readable when area cannot fit; no label is '
      'placed when furniture blocks every candidate',(){
    final narrow=Path()..addRect(const Rect.fromLTWH(0,0,36,23));
    final compact=CadRoomLabel.place(CadDimensionLayout(1),narrow,
      const Offset(18,11.5),_longName,'120.0 м²');
    expect(compact,isNotNull);
    try{
      expect(compact!.area,isNull);
      expect(compact.title.didExceedMaxLines,isTrue);
      _inside(compact.bounds,narrow);
    }finally{compact?.dispose();}
    final fullyBlocked=CadRoomLabel.place(CadDimensionLayout(1),
      Path()..addRect(const Rect.fromLTWH(0,0,300,200)),
      const Offset(150,100),'Кабинет','12.0 м²',
      avoid:[const Rect.fromLTWH(0,0,300,200)]);
    expect(fullyBlocked,isNull);
  });

  test('room label respects short dimension boxes, witness lines and '
      'furniture without changing dimension hit target',(){
    final layout=CadDimensionLayout(1);
    final tiny=layout.place(const Offset(125,75),const Offset(133,75),80)!;
    final control=CadDimensionLayout(1).place(const Offset(125,75),
      const Offset(133,75),80);
    expect(tiny,control);
    final witnessFrom=const Offset(50,102),witnessTo=const Offset(210,102);
    layout.protectRoomLine(witnessFrom,witnessTo);
    final obstacle=const Rect.fromLTWH(90,60,80,85);
    final room=Path()..addRect(const Rect.fromLTWH(0,0,260,210));
    final label=CadRoomLabel.place(layout,room,const Offset(130,105),
      _longName,'12.0 м²',avoid:[obstacle]);
    expect(label,isNotNull);
    try{
      expect(label!.bounds.inflate(2).overlaps(tiny),isFalse);
      expect(label.bounds.inflate(2).overlaps(obstacle),isFalse);
      expect(label.bounds.inflate(2).overlaps(
        Rect.fromPoints(witnessFrom,witnessTo).inflate(1)),isFalse);
      _inside(label.bounds,room);
    }finally{label?.dispose();}
  });

  test('production white-CAD raster labels stay in room clear of furniture '
      'and dimensions; hiding furniture permits center again',()async{
    final floor=PrecisionPlan.preview(FloorPlan(id:'f',name:'Этаж'),
      PlanEdit.room,[0,0,4000,3000,100,0]);
    GeometryService.syncRoomMetadata(floor);
    floor.roomMetas.single.name=_longName;
    final face=GeometryService.roomFaces(floor).single;
    final center=const Offset(30,30)+Offset(face.centroid.x,face.centroid.y)*.1;
    final room=_path(face.innerPolygon.map((p)=>const Offset(30,30)+Offset(p.x,p.y)*.1).toList());
    const rotation=30.0;
    floor.planObjects.add(PlanObject(id:'table',catalogId:'dining-table-1800',
      type:PlanObjectType.furniture,xMm:face.centroid.x,yMm:face.centroid.y,
      widthMm:1600,depthMm:1000,heightMm:750,rotationDeg:rotation));
    final angle=rotation*math.pi/180;
    final footprint=Rect.fromCenter(center:center,
      width:160*math.cos(angle).abs()+100*math.sin(angle).abs(),
      height:160*math.sin(angle).abs()+100*math.cos(angle).abs());
    final base=await _render(floor,labels:false);
    final noDims=await _render(floor,labels:false,dimensions:false);
    final labeled=await _render(floor,labels:true);
    final hiddenBase=await _render(floor,labels:false,furniture:false);
    final hiddenLabel=await _render(floor,labels:true,furniture:false);
    var changed=0,hiddenCenterChanges=0;
    for(var y=0;y<400;y++){
      for(var x=0;x<500;x++){
        final p=Offset(x+.5,y+.5);
        if(_pixel(base,x,y)!=_pixel(labeled,x,y)){
          changed++;
          expect(room.contains(p),isTrue);
          expect(footprint.contains(p),isFalse);
          expect(_pixel(base,x,y),_pixel(noDims,x,y),
            reason:'room label must not paint over a dimension');
        }
        if((p-center).distance<15&&
            _pixel(hiddenBase,x,y)!=_pixel(hiddenLabel,x,y))hiddenCenterChanges++;
      }
    }
    expect(changed,greaterThan(30));
    expect(hiddenCenterChanges,greaterThan(10));
  });
}


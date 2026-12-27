import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/widgets/cad_ivory_objects.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('ivory drawing respects measured object geometry and restores canvas',() async {
    final recorder=ui.PictureRecorder();
    final canvas=ui.Canvas(recorder);
    canvas.drawColor(const ui.Color(0xfff4e9df),ui.BlendMode.src);
    final items=<(String,double,double,double,double,double)>[
      ('bed-160',1700,2100,255,318,0),
      ('sofa-3',2200,900,813,162,0),
      ('table-round',870,870,721,444,0),
      ('armchair',870,880,1020,456,0),
      ('wardrobe-3',1500,600,252,715,0),
      ('chair',480,520,560,389,0),
      ('chair',480,520,547,550,180),
      ('kitchen-oven',600,600,609,716,0),
      ('kitchen-sink',600,600,795,716,0),
      ('fridge',600,650,1005,716,0),
      ('bath',750,1700,276,985,90),
      ('toilet',390,700,597,981,0),
      ('sink',600,500,792,978,0),
      ('shower',900,900,1036,982,0),
    ];
    for(final (id,w,h,x,y,angle) in items){
      final object=PlanObject(id:id,type:PlanObjectType.furniture,catalogId:id,
        xMm:0,yMm:0,widthMm:w,depthMm:h,heightMm:700,rotationDeg:angle);
      final saved=object.toJson();
      final count=canvas.getSaveCount();
      CadIvoryObjects.draw(canvas,object,ui.Offset(x,y),.24,1);
      expect(canvas.getSaveCount(),count);
      expect(object.toJson(),saved);
    }
    // Exercise the same shapes at apartment scale and arbitrary rotation.
    for(final (id,w,h,_,_,angle) in items){
      final sample=PlanObject(id:id,type:PlanObjectType.furniture,catalogId:id,
        xMm:0,yMm:0,widthMm:w,depthMm:h,heightMm:700,rotationDeg:angle+37);
      final count=canvas.getSaveCount();
      final before=canvas.getTransform().toList();
      CadIvoryObjects.draw(canvas,sample,const ui.Offset(-400,-400),.04,.55);
      expect(canvas.getSaveCount(),count);
      expect(canvas.getTransform().toList(),before);
    }
    final picture=recorder.endRecording();
    final image=await picture.toImage(1200,1160);
    final data=await image.toByteData(format:ui.ImageByteFormat.png);
    expect(data, isNotNull);
    final file=File('build/cad-preview/objects.png');
    file.parent.createSync(recursive:true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
    image.dispose();
    picture.dispose();
  });
}

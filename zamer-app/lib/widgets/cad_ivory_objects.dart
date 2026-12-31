import 'dart:math' as math;
import 'ivory_projections.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/object_catalog.dart';

/// All proportions below are local to the measured footprint.
/// Light direction stays fixed in plan space when the user turns a piece.
class CadIvoryObjects {
  CadIvoryObjects._(this.c,this.w,this.h,this.z,double radians)
      : light=Offset.fromDirection(2.15-radians);
  final Canvas c;
  final double w,h,z;
  final Offset light;
  double get s=>math.min(w,h);
  double get px=>1/math.max(.28,z);
  static const milk=Color(0xfffffdf7), linen=Color(0xfff0e2d6),
    edge=Color(0xffb7a58f), seam=Color(0xffbcaa98), ivory=Color(0xfffaf1e8);
  static void draw(Canvas canvas,PlanObject object,Offset center,double scale,double zoom){
    final width=object.widthMm*scale,depth=object.depthMm*scale;
    if(width<=0 || depth<=0 || !width.isFinite || !depth.isFinite)return;
    final angle=object.rotationDeg*math.pi/180;
    canvas.save();
    canvas.translate(center.dx,center.dy);
    canvas.rotate(angle);
    canvas.translate(-width/2,-depth/2);
    if(width*zoom>14&&depth*zoom>14&&object.elevationMm<100){
      final d=Offset.fromDirection(2.15-angle,2.4/zoom);
      final box=Rect.fromLTWH(0,0,width,depth).deflate(math.min(width,depth)*.08);
      canvas.drawRRect(RRect.fromRectAndRadius(box.shift(d),Radius.circular(math.min(width,depth)*.11)),
        Paint()..color=const Color(0x50463020)..maskFilter=MaskFilter.blur(BlurStyle.normal,3.8/zoom));
    }
    if(IvoryProjections.instance.draw(canvas,object,width,depth)){
      canvas.restore();
      return;
    }
    CadIvoryObjects._(canvas,width,depth,zoom,angle)._paint(
      (object.catalogId.startsWith('zm_')
        ? '${ObjectCatalog.symbol(object.catalogId)} ${ObjectCatalog.byId(object.catalogId).name}'
        : object.catalogId.isEmpty ? object.label : object.catalogId).toLowerCase());
    canvas.restore();
  }

  Rect rect(double x,double y,double a,double b)=>Rect.fromLTWH(x*w,y*h,a*w,b*h);
  Offset p(double x,double y)=>Offset(w*x,h*y);
  Path shape(Rect r,double radius)=>radius<0?(Path()..addOval(r)):
    (Path()..addRRect(RRect.fromRectAndRadius(r,Radius.circular(radius*s))));
  void line(double x,double y,double a,double b,{Color color=seam,double weight=.6}){
    c.drawLine(p(x,y),p(a,b),Paint()..color=color..strokeCap=StrokeCap.round
      ..strokeWidth=math.min(weight*px,.045*s));
  }
  void relief(Path path,{double lift=0, bool inset=false, Color base=linen}){
    final r=path.getBounds();
    final d=math.min(6*px,s*lift*.73);
    if(d>0){
      c.drawPath(path.shift(light*d),Paint()..color=const Color(0x484e3521)
        ..maskFilter=MaskFilter.blur(BlurStyle.normal,math.max(.55*px,d*.86)));
      c.drawPath(path.shift(light*(d*.29)),Paint()..color=const Color(0x40523c27));
    }
    final dir=Alignment(light.dx,light.dy);
    c.drawPath(path,Paint()..shader=LinearGradient(begin:-dir,end:dir,
      colors: inset ? const [Color(0xffd5c1af),Color(0xffe6dacb),milk]
        : [milk,ivory,base],stops:const [0,.38,1]).createShader(r));
    // A shallow, rounded rim, with fixed world-space illumination.
    // Avoid extra passes on the smallest symbols.
    if(!inset && r.shortestSide>9*px){
      final band=math.min(12*px,r.shortestSide*.095);
      final rim=Paint()..style=PaintingStyle.stroke;
      c.save();
      c.clipPath(path);
      for(final f in const [1.0,.48,.18]){
        rim.strokeWidth=2*band*f;
        rim.shader=LinearGradient(begin:-dir,end:dir,colors:[
          Colors.white.withValues(alpha:.28),
          const Color(0x04fff9ef),
          const Color(0x1661432b),
        ]).createShader(r);
        c.drawPath(path,rim);
      }
      c.restore();
    }
    c.drawPath(path,Paint()..style=PaintingStyle.stroke
      ..strokeWidth=math.min(.9*px,.04*s)
      ..shader=LinearGradient(begin:-dir,end:dir,colors:inset?
        const [edge,milk]:const [Colors.white,Color(0xffd5c6b4),edge]).createShader(r));
  }
  void block(double x,double y,double a,double b,double radius,
      {double lift=0,bool inset=false,Color base=linen}){
    relief(shape(rect(x,y,a,b),radius),lift:lift,inset:inset,base:base);
  }
  void disc(double x,double y,double r,{bool inset=true}){
    relief(Path()..addOval(Rect.fromCircle(center:p(x,y),radius:r*s)),inset:inset);
  }
  void pillow(double x,double width){
    block(x,.092,width,.198,.032,lift:.019);
  }

  static final _patterns=<String,RegExp>{};
  void _paint(String id){
    bool has(String pattern)=>_patterns.putIfAbsent(pattern,()=>RegExp(pattern)).hasMatch(id);
    if(has(r'^bed|кроват')){
      block(0,0,1,1,.065,lift:.05);
      block(0,0,1,.065,.028,lift:.01);
      if(w/h<.64){pillow(.16,.68);}else{pillow(.056,.427);pillow(.517,.427);}
      final duvet=shape(rect(.008,.309,.984,.685),.045);
      relief(duvet,lift:.018);
      c.save();
      c.clipPath(duvet);
      final crease=Path()..moveTo(.055*w,.309*h)..lineTo(.65*w,h)
        ..lineTo(w,h)..lineTo(w,.309*h)..close();
      final normal=Offset(-.691*h,.595*w);
      final d=normal/normal.distance*math.min(7*px,.028*s);
      c.drawPath(crease.shift(d),Paint()..color=const Color(0x48684932)
        ..maskFilter=MaskFilter.blur(BlurStyle.normal,d.distance*.9));
      c.drawPath(crease,Paint()..shader=const LinearGradient(
        begin:Alignment.topRight,end:Alignment.bottomLeft,colors:[milk,linen])
        .createShader(duvet.getBounds()));
      c.restore();
    }else if(has('sofa|диван|armchair|lounge-chair|кресло')){
      final corner=id.contains('corner');
      final n=has('chair|кресло')?1:has('sofa-2')?2:3;
      final depth=corner ? .61:1.0;
      final arm=n==1 ? .155:.083;
      block(0,0,1,depth,.08,lift:.087);
      final a=(1-2*arm)/n;
      for(var i=0;i<n;i++){
        final x=arm+i*a;
        block(x,.217*depth,a,(corner&&i==0?1.0:depth)-.22*depth,.052,lift:.02);
        block(x,.008,a,.235*depth,.057,lift:.024);
      }
      for(final x in [0.0,1-arm]){
        block(x,.035*depth,arm,.95*depth,.058,lift:.019);
      }
    }else if(has('wardrobe|шкаф|bookcase')){
      block(0,0,1,1,.024,lift:.078);
      final n=math.max(1,(w/h).round());
      for(int i=0;i<n;i++){
        final x=i/n;
        block(x+.02/n,.04,.96/n,.92,.012,inset:true);
        if(w*z/n>=16){
          line(x+.12/n,.18,x+.88/n,.18,weight:.85);
          for(int j=1;j<=3;j++){
            final t=x+j/(4*n);
            line(t,.24,t,.56);
          }
          line(x+.02/n,.71,x+.98/n,.71);
          if(h*z>30)line(x+.02/n,.84,x+.98/n,.84);
        }
      }
      line(.02,.925,.98,.925,color:Colors.white);
    }else if(has('chair|стул|stool')){
      block(.02,.045,.96,.95,.16,lift:.10);
      block(.06,.13,.88,.84,.13,lift:.022);
      if(!id.contains('stool'))block(0,0,1,.16,.08,lift:.035);
    }else if(has('rug|ковёр|ковер')){
      final round=id.contains('round');
      for(final inset in [0.0,.034]){
        final path=shape(rect(0,0,1,1).deflate(inset*s),round?-1:.025);
        c.drawPath(path,Paint()..color=inset==0?const Color(0xffded1c2):const Color(0xffe8ddce));
      }
    }else if(has('table|стол|ottoman|пуф|desk')){
      final round=has('round|oval|круг|овал');
      block(0,0,1,1,round?-1:.065,lift:.113);
      if(has('desk'))line(.04,.87,.96,.87);
    }else if(has('toilet|унитаз|bidet|биде')){
      block(.045,.15,.91,.85,-1,lift:.096);
      block(.075,.25,.85,.7,-1,lift:.027);
      if(!has('bidet|биде')){
        block(0,0,1,.245,.068,lift:.04);
        disc(.5,.113,.063);
      }else{block(.19,.35,.62,.48,-1,inset:true);}
    }else if(has('bath|ванн|shower|душ')){
      final bath=has('bath|ванн');
      final oval=id.contains('freestanding');
      block(0,0,1,1,oval?-1:bath ? .12:.035,lift:.066);
      final r=rect(0,0,1,1).deflate(s*.078);
      relief(shape(r,oval?-1:bath ? .16:.03),inset:true);
      disc(w>=h ? .2:.5,w>=h ? .5:.2,.036);
      if(!bath){
        line(.96,.04,.96,.96,weight:1.6);line(.04,.96,.96,.96,weight:1.6);
        line(.41,.92,.59,.92,weight:1.4);
      }
    }else if(has('sink|vanity|basin|раковин|мойк')){
      final round=id.contains('round');
      block(0,0,1,1,round?-1:.065,lift:.075);
      block(.095,.205,.81,.71,round?-1:.085,inset:true);
      disc(.5,.58,.04);
      block(.463,.06,.074,.29,.037,lift:.026);
      line(.51,.095,.51,.31,color:Colors.white);
    }else if(has('oven|hob|плит|вароч')){
      block(0,0,1,1,.026,lift:.055);
      block(.055,.055,.89,.89,.032,inset:true);
      for(final x in [.29,.71]){
        for(final y in [.28,.69]){
          final r=x==.29 ? .143:.164;
          c.drawCircle(p(x,y),s*r,Paint()..color=edge..style=PaintingStyle.stroke
            ..strokeWidth=math.min(px,.035*s));
        }
      }
    }else if(has('plant|растен')){
      disc(.5,.5,.33,inset:false);
      for(int i=0;i<11;i++){
        c.save();c.translate(w/2,h/2);c.rotate(i*2.4);
        final length=s*(i.isEven ? .46:.34);
        relief(Path()..moveTo(0,0)..quadraticBezierTo(-.19*s,-length*.5,0,-length)
          ..quadraticBezierTo(.17*s,-length*.5,0,0)..close(),lift:.023);
        c.restore();
      }
    }else if(has('lamp|pendant|chandelier|светильник')){
      c.drawCircle(p(.5,.5),s*.8,Paint()..shader=RadialGradient(
        colors:const [Color(0x99ffce72),Color(0x00ffca65)])
        .createShader(Rect.fromCircle(center:p(.5,.5),radius:s*.8)));
      block(0,0,1,1,has('linear|track') ? .08:-1,lift:.06);
    }else{
      block(0,0,1,1,.041,lift:.065);
      if(has('fridge|washer|dryer|холодил')){
        block(.024,.82,.952,.18,.04,lift:.02);
        line(.13,.91,.51,.91,weight:1.2);
      }else if(has('kitchen|dresser|console|тумб')){
        line(.025,.88,.975,.88);
        line(.34,.935,.66,.935,color:edge,weight:1.25);
      }
    }
  }
}

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../widgets/electrical_plan_painter.dart';
import '../models/electrical_route_3d.dart';
import 'electrical_job.dart';
import 'electrical_p36.dart';
import 'electrical_schemes.dart';

/// Offline raster pages use the same device fonts and plan symbols as the editor.
Future<Uint8List> electricalReport(ElectricalJob job) async{
  final doc=pw.Document();
  final floor=job.floor,board=PanelPlan(job.floor);
  late ui.PictureRecorder recorder;
  late Canvas canvas;
  var page=0,y=0.0;
  TextPainter text(String value,double size,{bool strong=false})=>TextPainter(
    text:TextSpan(text:value,style:TextStyle(fontSize:size,color:const Color(0xff242933),
      fontWeight:strong?FontWeight.bold:FontWeight.normal,height:1.28)),
    textDirection:TextDirection.ltr)..layout(maxWidth:960);
  void start(){
    recorder=ui.PictureRecorder();
    canvas=Canvas(recorder)..drawColor(Colors.white,BlendMode.src);
    text('ЗАМЕР    /    ЭЛЕКТРИКА                                       Лист ${++page}',23,strong:true)
      ..paint(canvas,const Offset(50,30))..dispose();
    text('Эскиз для проверки. Перед монтажом сверить на объекте.',19)
      ..paint(canvas,const Offset(50,1440))..dispose();
    y=90;
  }
  Future<void> finish()async{
    final pic=recorder.endRecording();
    final img=await pic.toImage(1060,1500);
    pic.dispose();
    final png=await img.toByteData(format:ui.ImageByteFormat.png);
    img.dispose();
    final data=pw.MemoryImage(png!.buffer.asUint8List());
    doc.addPage(pw.Page(pageFormat:PdfPageFormat.a4,margin:pw.EdgeInsets.zero,
      build:(_)=>pw.Image(data,fit:pw.BoxFit.contain)));
  }
  Future<void> line(String value,{bool title=false})async{
    final p=text(value,title?30:22,strong:title);
    if(y+p.height>1410){await finish();start();}
    p.paint(canvas,Offset(50,y));y+=p.height+13;p.dispose();
  }
  start();
  await line(floor.name,title:true);
  final coords=<Offset>[for(final n in floor.nodes)Offset(n.xMm,n.yMm),
    for(final p in floor.electricalPoints)Offset(p.xMm,p.yMm),
    for(final r in floor.electricalNetwork?.routes3d??const <ElectricalRoute3d>[])for(final v in r.vertices)Offset(v.xMm,v.yMm)];
  if(coords.isNotEmpty){
    final xs=coords.map((p)=>p.dx),ys=coords.map((p)=>p.dy);
    final x=xs.reduce(math.min),top=ys.reduce(math.min);
    final w=xs.reduce(math.max)-x,h=ys.reduce(math.max)-top;
    final k=math.min(850/math.max(1,w),680/math.max(1,h)).toDouble();
    canvas.save();
    canvas.translate(50,y);
    ElectricalPlanPainter(floor:floor,scale:k,origin:Offset(480-(x+w/2)*k,400-(top+h/2)*k),
      showLegacyLines:false,show3dRoutes:true,showPointLabels:false,faceMarkers:true,
      cableTags:true,controllerBadges:job.boxes).paint(canvas,const Size(960,800));
    canvas.restore();
    y+=835;
  }
  await line('Щит · группы',title:true);
  await line('Ввод · ${rating(board.supply.inputBreakerAmps," А")}');
  for(final (i,l) in board.lines.indexed){
    final d=board.device(i);
    await line('C${i+1}  ${board.title(i)}  /  ${board.label(i)}  ${board.shared(i)??""}  ${d==null?"":PanelPlan.differential(d)}');
    for(var k=0;k<l.pointIds.length;k+=4){
      await line(l.pointIds.skip(k).take(4).map(job.name).join('  ·  '));
    }
  }
  for(final id in job.design.masters.keys){
    final targets=MasterLight.targets(floor,id);
    await line('Мастер · ${job.name(id)} · управление светом',title:true);
    for(final g in floor.lightGroups.where((g)=>targets.contains(g.id))){
      await line('${g.name} · светильников ${g.lightIds.length}');
    }
  }
  await line('Кабели и соединения · ${job.completed} / ${job.steps.length}',title:true);
  for(final step in job.steps){
    await line('${!step.valid?"[Проверить]":job.design.installed.contains(step.token)?"[Готово]":"[ ]"} ${step.title}');
    for(final row in step.body.split('\n')){await line(row);}
  }
  for(final work in [false,true]){
    await line(work?'Работы':'Материалы · запас ${job.design.reservePercent}% при отсутствии заданного',title:true);
    for(final e in job.items.entries.where((e)=>e.value.work==work)){
      final i=e.value,p=job.design.electricalPrices[e.key]??0;
      await line('${i.name}  ·  ${i.qty.toStringAsFixed(2)} ${i.unit}  ×  ${p==0?"нет цены":"$p ₽  =  ${(i.qty*p).toStringAsFixed(2)} ₽"}');
    }
    await line('По указанным ценам · ${job.sum(work).toStringAsFixed(2)} ₽');
  }
  await line('Без цены · ${job.unpriced}');
  for(final n in job.notes){await line(n);}
  await finish();
  return doc.save();
}

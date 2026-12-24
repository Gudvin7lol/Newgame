import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../models/models.dart';
import '../widgets/floor_plan_painter.dart';
import '../widgets/electrical_plan_painter.dart';
import 'geometry_service.dart';
import 'electrical_cable_journal_service.dart';
import 'engineering_service.dart';
import 'estimate_service.dart';
import 'project_financial_report_service.dart';
import 'measurement_review_service.dart';
import 'room_interior_dimensions_service.dart';

class ReportService {
  /// Financial control report shares the same raster-backed PDF pipeline as
  /// the measurement sheets, so Russian labels do not depend on PDF core fonts.
  static Future<void> shareFinancialPdf(MeasureProject project) async {
    final bytes = await buildFinancialPdf(project);
    final safe = project.name.replaceAll(
      RegExp(r'[^a-zA-Zа-яА-Я0-9_-]+'), '_');
    await Printing.sharePdf(
      bytes: bytes, filename: 'Замер_отчёт_$safe.pdf');
  }

  static Future<Uint8List> buildFinancialPdf(
    MeasureProject project, {DateTime? at}
  ) async {
    final r = ProjectFinancialReportService.build(project, at: at);
    final fmt = (num value) => value.toStringAsFixed(2);
    final blocks = <(String, List<String>)>[
      ('Сводка по объекту', [
        'Отчёт сформирован: ${r.createdAt.toIso8601String()}',
        'Адрес: ${r.projectAddress}',
        'План материалов, оценено: ${fmt(r.budget.plannedMaterials)} ₽',
        'План работ, оценено: ${fmt(r.budget.plannedLabor)} ₽',
        'План всего, оценено: ${fmt(r.budget.plannedTotal)} ₽',
        'Оплачено материалов: ${fmt(r.budget.actualMaterials)} ₽',
        'Оплачено работ: ${fmt(r.budget.actualLabor)} ₽',
        'Все оплаты, итог: ${fmt(r.budget.actualTotal)} ₽',
        'Принято работ по известным расценкам: '
            '${fmt(r.workValue.acceptedPricedValue)} ₽',
        'Без цены в смете: ${r.budget.unpricedCount}',
        'Расчётные цены упаковок: ${r.budget.derivedPackagePrices}',
        'Принятые работы без ставок: '
            '${r.workValue.unpricedAcceptedTasks}',
        'Принятые объёмы на проверке: '
            '${r.workValue.flaggedAcceptedTasks}',
        'Закупки со старой спецификацией: '
            '${r.unlinkedActivePurchases}',
        'Закупки без привязанного платежа: '
            '${r.unpaidLinkedPurchases}',
        'Позиции с нехваткой / сверх плана: '
            '${r.underboughtPositions} / ${r.overboughtPositions}',
        'Открытых замечаний: ${r.openIssues}',
        'Оплат материалов без привязки к закупке: '
            '${r.unlinkedMaterialPayments}',
        'Отменённых закупок с действующей оплатой: '
            '${r.cancelledPurchasesWithOutstandingPayment}',
        r.budget.completeEstimate
          ? 'Разница текущего плана и оплат: '
              '${fmt(r.budget.plannedTotal - r.budget.actualTotal)} ₽'
          : 'Разница плана и оплат не определена: '
              'в смете есть позиции без подтверждённой цены',
        'План рассчитывается по ТЕКУЩЕЙ геометрии и не заморожен.',
        'Оплата, количество закупок и приёмка работ не суммируются.',
        'Разница плана и оплат НЕ является прибылью или долгом.',
        'Полная история и точные численные данные доступны в CSV.',
      ]),
      ('Закупленные материалы', [
        for (final p in r.purchases)
          '${p.name}: план ${fmt(p.planned)} ${p.unit}; '
          'куплено ${fmt(p.purchased)}; '
          'осталось ${fmt(p.remaining)}; избыток ${fmt(p.excess)}; '
          'оплачено ${fmt(p.paidLinked)} ₽'
          '${p.derivedPrice ? ' (цена упаковки расчётная)' : ''}',
      ]),
      ('Работы и приёмка', [
        for (final w in r.works)
          '${w.title} (${w.roomName}): '
          'план ${fmt(w.planned)} ${w.unit}; '
          'сделано ${fmt(w.done)}; принято ${fmt(w.accepted)}; '
          'оплачено ${fmt(w.paid)} ₽; '
          '${w.unitRate == null ? 'нет ставки' : 'оценка принятого ${fmt(w.acceptedValue!)} ₽'}'
          '${w.needsReview ? ' (нужна сверка)' : ''}',
      ]),
      ('Журнал оплат', [
        for (final e in r.cashEntries)
          '${e.at.toIso8601String().split('T').first}: '
          '${e.isReversal ? 'корректировка' : 'оплата'} '
          '${fmt(e.signedAmount)} ₽; '
          '${e.description}; '
          '${e.purchaseId == null ? '' : 'чек ${e.purchaseId}; '}'
          '${e.taskId == null ? '' : 'работа ${e.taskId}'}',
      ]),
      ('Журнал закупленных количеств', [
        for (final e in r.purchaseEntries)
          '${e.at.toIso8601String().split('T').first}: '
          '${e.isReversal ? 'корректировка' : 'закупка'} '
          '${fmt(e.signedQuantity)} ${e.unit}; '
          '${e.estimateKey}',
      ]),
    ];
    final doc = pw.Document();
    var page = 0;
    for (final block in blocks) {
      final wrapped = <String>[];
      for (final line in block.$2) {
        wrapped.addAll(_wrapFinancialLine(line));
      }
      if (wrapped.isEmpty) wrapped.add('Нет записей');
      for (var start = 0; start < wrapped.length; start += 22) {
        final title = start == 0
            ? block.$1 : '${block.$1} (продолжение)';
        final image = await _renderFinancialPage(
          r.projectName, title, wrapped.skip(start).take(22).toList(),
          ++page,
        );
        doc.addPage(pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) =>
              pw.Image(pw.MemoryImage(image), fit: pw.BoxFit.cover),
        ));
      }
    }
    return doc.save();
  }

  static List<String> _wrapFinancialLine(String value) {
    final result = <String>[];
    var remaining = value.replaceAll(RegExp(r'[\r\n]+'), ' ');
    while (remaining.length > 82) {
      var cut = remaining.lastIndexOf(' ', 82);
      if (cut < 40) cut = 82;
      result.add(remaining.substring(0, cut));
      remaining = remaining.substring(cut).trimLeft();
    }
    if (remaining.isNotEmpty) result.add(remaining);
    return result;
  }

  static Future<Uint8List> _renderFinancialPage(
      String projectName, String title, List<String> lines, int page) async {
    const size = Size(1240, 1754);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    canvas.drawRect(
      const Rect.fromLTWH(0, 0, 1240, 22),
      Paint()..color = const Color(0xFFF1AF91),
    );
    _text(canvas, 'ЗАМЕР / ОТЧЁТ ПО ОБЪЕКТУ',
      const Offset(75, 60), 19, FontWeight.w800);
    _text(canvas, projectName, const Offset(75, 108),
      26, FontWeight.w800, maxWidth: 1090);
    _text(canvas, title, const Offset(75, 175),
      33, FontWeight.w800, maxWidth: 1090);
    canvas.drawRect(
      const Rect.fromLTWH(75, 235, 1090, 2),
      Paint()..color = const Color(0xFFDFE2E5),
    );
    var y = 265.0;
    for (final line in lines) {
      _text(canvas, line, Offset(82, y),
          20, FontWeight.w500, maxWidth: 1080);
      y += 60;
    }
    _text(canvas, 'Текущий расчёт • не акт приёмки и не платёжный документ',
        const Offset(75, 1642), 16, FontWeight.w400);
    _textRight(canvas, 'Стр. $page',
      const Offset(1160, 1687), 16, FontWeight.w600);
    return _toPng(recorder, size);
  }

  static Future<void> shareDrawingSet(MeasureProject project,FloorPlan floor,bool large,int scale)async{
    final bytes=await drawingSet(project,floor,large,scale);
    await Printing.sharePdf(bytes:bytes,filename:'Zamer_${large?"A3":"A4"}_1-$scale.pdf');
  }

  static Future<Uint8List> drawingSet(MeasureProject project,FloorPlan original,bool large,int scale)async{
    final floor=FloorPlan.fromJson(original.toJson());
    GeometryService.syncRoomMetadata(floor);
    if(floor.walls.isEmpty||![20,50,100].contains(scale))throw StateError('Постройте контур и выберите масштаб');
    final fmt=(large?PdfPageFormat.a3:PdfPageFormat.a4).landscape;
    const px=5.0;
    final size=Size(large?2100:1485,large?1485:1050);
    final frame=Rect.fromLTRB(65,118,size.width-65,size.height-92);
    final doc=pw.Document();
    int page=0;
    Future<void> sheet(String title,void Function(Canvas) draw)async{
      final rec=ui.PictureRecorder(),c=Canvas(rec);
      c.drawRect(Offset.zero&size,Paint()..color=Colors.white);
      _text(c,title,const Offset(65,42),27,FontWeight.w800);
      _textRight(c,'${floor.name}  /  ${++page}',Offset(size.width-65,45),20,FontWeight.w700);
      c.drawLine(Offset(65,95),Offset(size.width-65,95),Paint()..color=Colors.black..strokeWidth=2);
      draw(c);
      _text(c,project.name,Offset(65,size.height-60),17,FontWeight.w600);
      _textRight(c,'ЗАМЕР    /    ${large?"А3":"А4"}    /    мм',Offset(size.width-65,size.height-60),17,FontWeight.w700);
      final data=await _toPng(rec,size);
      final image=pw.MemoryImage(data);
      doc.addPage(pw.Page(pageFormat:fmt,margin:pw.EdgeInsets.zero,build:(_)=>pw.Image(image,width:fmt.width,height:fmt.height,fit:pw.BoxFit.fill)));
    }
    final k=px/scale;
    final nodes={for(final n in floor.nodes)n.id:Offset(n.xMm,n.yMm)};
    final bounds=(Path()..addPolygon(nodes.values.toList(),false)).getBounds();
    final pad=floor.walls.map((w)=>w.thicknessMm).reduce(math.max)*k;
    if(bounds.width*k+pad>frame.width-40||bounds.height*k+pad>frame.height-40)throw StateError('План не помещается. Выберите более крупный лист или меньший масштаб.');
    Offset map(Offset p)=>frame.center+(p-bounds.center)*k;
    final faces=GeometryService.roomFaces(floor);
    for(final phase in ProjectLayer.values){
      if(phase!=ProjectLayer.existing&&!floor.walls.any((w)=>w.projectLayer==phase||phase==ProjectLayer.demolition&&w.demolition))continue;
      final title=switch(phase){ProjectLayer.existing=>'Обмерный план',ProjectLayer.demolition=>'Демонтаж',ProjectLayer.proposed=>'Монтаж'};
      await sheet('$title    /    1:$scale    /    печать 100 %',(c){
        for(final w in floor.walls){
          final remove=w.demolition||w.projectLayer==ProjectLayer.demolition;
          if(phase==ProjectLayer.proposed?remove:w.projectLayer==ProjectLayer.proposed)continue;
          final a=map(nodes[w.startNodeId]!),b=map(nodes[w.endNodeId]!);
          if(a==b)continue;
          final u=(b-a)/(b-a).distance,n=Offset(-u.dy,u.dx);
          final ink=Paint()..strokeWidth=w.thicknessMm*k..color=phase==ProjectLayer.demolition&&remove?Colors.red:phase==ProjectLayer.proposed&&w.projectLayer==phase?Colors.blue:const Color(0xff3d4347);
          Offset cursor=a;
          for(final o in w.openings.toList()..sort((x,y)=>x.offsetFromStartMm.compareTo(y.offsetFromStartMm))){
            final end=a+u*(o.offsetFromStartMm*k);
            c.drawLine(cursor,end,ink);cursor=end+u*(o.widthMm*k);
            if(o.type==OpeningType.window)c.drawLine(end,cursor,Paint()..color=Colors.blueGrey..strokeWidth=2);
            for(final e in [end,cursor])c.drawLine(e-n*ink.strokeWidth*.5,e+n*ink.strokeWidth*.5,Paint()..color=Colors.black..strokeWidth=1);
          }
          c.drawLine(cursor,b,ink);
        }
        for(final f in faces){
          final centre=map(Offset(f.centroid.x,f.centroid.y));
          _text(c,'${floor.roomMetaByKey(f.key)?.name??""}\n${f.areaM2.toStringAsFixed(2)} м²',centre-const Offset(32,16),13,FontWeight.w700,maxWidth:112);
          for(final d in RoomInteriorDimensionsService.forFace(f)){
            final a=map(Offset(d.start.x,d.start.y)),b=map(Offset(d.end.x,d.end.y)),v=b-a;
            if(v.distance<46)continue;
            final n=Offset(-v.dy,v.dx)/v.distance;
            c.drawLine(a+n*13,b+n*13,Paint()..color=Colors.blueGrey..strokeWidth=.7);
            for(final p in [a,b])c.drawLine(p,p+n*17,Paint()..color=Colors.blueGrey..strokeWidth=.7);
            final mid=(a+b)*.5+n*22;
            c.save();c.translate(mid.dx,mid.dy);c.rotate(v.direction+(v.dx<0?math.pi:0));
            _text(c,'${d.lengthMm.round()}',const Offset(-14,-7),12,FontWeight.w600);c.restore();
          }
        }
        final y=size.height-77;
        c.drawLine(Offset(65,y),Offset(65+50*px,y),Paint()..color=Colors.black..strokeWidth=3);
        _text(c,'50 мм на бумаге',Offset(335,y-11),15,FontWeight.w600);
      });
    }
    final rows=<String>[
      for(final f in faces)'${floor.roomMetaByKey(f.key)?.name}     /     ${f.areaM2.toStringAsFixed(2)} м²     /     стены ${GeometryService.roomNetWallAreaM2(floor,f).toStringAsFixed(2)} м²',
      for(final w in floor.walls)for(final o in w.openings)
        'Стена ${floor.walls.indexOf(w)+1}    /    ${o.type==OpeningType.window?"Окно":o.archRise>0?"Арка":"Дверь"}    /    ${o.widthMm.round()} × ${o.heightMm.round()}    /    отступ ${o.offsetFromStartMm.round()}    /    низ ${o.sillHeightMm.round()}',
    ];
    for(int i=0;i<rows.length;i+=18){
      await sheet('Экспликация и ведомость проёмов',(c){
        int row=0;
        for(final value in rows.skip(i).take(18)){
          _text(c,value,Offset(68,130.0+row*44),20,FontWeight.w500,maxWidth:frame.width-10);row++;
        }
      });
    }
    for(final f in faces){
      for(int start=0;start<f.edges.length;start+=4){
        await sheet('Развёртки   /   ${floor.roomMetaByKey(f.key)?.name}   /   схема',(c){
          for(int i=start;i<math.min(start+4,f.edges.length);i++){
            final e=f.edges[i],w=floor.wallById(e.wallId)!,length=GeometryService.wallFaceLengthMm(f,e);
            final h=w.heightOverrideMm??GeometryService.roomHeightMm(floor,f);
            if(length<1||h<1)continue;
            final cell=Offset(frame.left+(i-start)%2*frame.width/2,frame.top+(i-start)~/2*frame.height/2);
            final s=math.min((frame.width/2-65)/length,(frame.height/2-85)/h);
            final box=Rect.fromLTWH(cell.dx+16,cell.dy+52,length*s,h*s);
            _text(c,'Стена ${floor.walls.indexOf(w)+1}    /    ${length.round()} × ${h.round()}',cell+const Offset(16,6),18,FontWeight.w700);
            final pen=Paint()..style=PaintingStyle.stroke..strokeWidth=2..color=Colors.black;
            c.drawRect(box,pen);
            for(final o in w.openings){
              final x=box.left+GeometryService.openingOffsetFromFaceStart(floor,f,e,o)*s;
              final top=box.bottom-(o.sillHeightMm+o.heightMm)*s;
              final rise=o.archRise*s,right=x+o.widthMm*s,bottom=box.bottom-o.sillHeightMm*s;
              final path=Path()..moveTo(x,bottom)..lineTo(x,top+rise);
              if(rise>0){path.arcTo(Rect.fromLTRB(x,top,right,top+2*rise),math.pi,math.pi,false);}
              else{path.lineTo(right,top);}
              c.drawPath(path..lineTo(right,bottom)..close(),pen);
            }
          }
        });
      }
    }
    return doc.save();
  }

  static Future<void> shareFloorPdf(
    MeasureProject project,
    FloorPlan floor,
  ) async {
    final bytes = await buildFloorPdf(project, floor);
    final safe = '${project.name}_${floor.name}'.replaceAll(
      RegExp(r'[^a-zA-Zа-яА-Я0-9_-]+'),
      '_',
    );
    await Printing.sharePdf(bytes: bytes, filename: 'Замер_$safe.pdf');
  }

  static Future<Uint8List> buildFloorPdf(
    MeasureProject project,
    FloorPlan floor,
  ) async {
    GeometryService.syncRoomMetadata(floor);
    final doc = pw.Document();
    final journal = ElectricalCableJournalService.create(floor);
    final paths = journal.routedPathIds;
    final summary = await _renderSummary(project, floor, paths.length);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(pw.MemoryImage(summary), fit: pw.BoxFit.cover),
      ),
    );

    final plan = await _renderPlan(project, floor);
    doc.addPage(
      pw.Page(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Image(pw.MemoryImage(plan), fit: pw.BoxFit.cover),
      ),
    );

    final faces = GeometryService.roomFaces(floor);
    for (final face in faces) {
      final room = await _renderRoom(project, floor, face);
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(room), fit: pw.BoxFit.cover),
        ),
      );
    }

    if (floor.electricalPoints.isNotEmpty) {
      final electrical = await _renderElectrical(project, floor, paths);
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4.landscape,
          margin: pw.EdgeInsets.zero,
          build: (_) =>
              pw.Image(pw.MemoryImage(electrical), fit: pw.BoxFit.cover),
        ),
      );
    }

    for (var start = 0; start < journal.rows.length; start += _rowsPerPage) {
      final image = await _renderCableJournal(floor, journal, start);
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(image), fit: pw.BoxFit.cover),
        ),
      );
    }

    if (faces.isNotEmpty || floor.serviceRuns.isNotEmpty) {
      for (var start = 0; start < math.max(1, faces.length); start += 9) {
        final engineering = await _renderEngineering(
          project,
          floor,
          faces.skip(start).take(9).toList(),
          start,
        );
        doc.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: pw.EdgeInsets.zero,
            build: (_) =>
                pw.Image(pw.MemoryImage(engineering), fit: pw.BoxFit.cover),
          ),
        );
      }
    }
    final issues = MeasurementReviewService.review(floor);
    final dimensionLines = <String>[];
    for (final wall in floor.walls) {
      final record = floor.dimensionRecords['wall:${wall.id}:length'];
      dimensionLines.add(
        'Стена ${wall.id}, длина по оси: ${floor.wallLengthMm(wall).round()} мм • '
        '${record?.source.label ?? 'расчётный размер'}'
        '${record == null ? '' : ' • ${record.author} • ${record.recordedAt.toLocal().toString().split('.').first}'}',
      );
      for (final opening in wall.openings) {
        for (final (label, key, value) in [
          ('отступ', 'offset', opening.offsetFromStartMm),
          ('высота', 'height', opening.heightMm),
        ]) {
          final entry = floor.dimensionRecords['opening:${opening.id}:$key'];
          dimensionLines.add(
            'Проём ${opening.id}, $label: ${value.round()} мм • '
            '${entry?.source.label ?? 'расчётный размер'}',
          );
        }
      }
    }
    for (final measure in floor.measures) {
      final source = floor.dimensionRecords['control:${measure.id}'];
      dimensionLines.add(
        'Контроль ${measure.id}, '
        '${measure.isInterior ? 'между внутренними углами' : 'по осям'}: '
        '${measure.measuredMm.round()} мм • '
        '${source?.source.label ?? 'источник не указан'}',
      );
    }
    // The engineering sheet must not silently label centreline distances
    // as a room's usable clear dimensions. Print the same room-side chains
    // that are visible in the CAD editor, using millimetre precision.
    final inside = RoomInteriorDimensionsService.forFloor(
      floor, faces: faces,
    );
    for (final face in faces) {
      final name = floor.roomMetaByKey(face.key)?.name ?? 'Помещение';
      final edges = inside.where((item) => item.faceKey == face.key).toList();
      if (edges.isEmpty) continue;
      for (var i = 0; i < edges.length; i++) {
        dimensionLines.add(
          '$name, внутренняя грань ${i + 1}, '
          'от угла до угла: ${edges[i].lengthMm.round()} мм',
        );
      }
    }
    for (final room in floor.roomMetas) {
      final source = floor.dimensionRecords['room:${room.id}:height'];
      dimensionLines.add(
        '${room.name}, высота: '
        '${(room.ceilingHeightMm ?? floor.defaultHeightMm).round()} мм • '
        '${source?.source.label ?? 'расчётный размер'}',
      );
    }
    for (var start = 0; start < issues.length; start += 22) {
      final sheet = await _renderReviewSheet(
        project,
        'Проверка обмера',
        issues.skip(start).take(22).map((e) => e.description).toList(),
      );
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(sheet), fit: pw.BoxFit.cover),
        ),
      );
    }
    for (var start = 0; start < dimensionLines.length; start += 28) {
      final sheet = await _renderReviewSheet(
        project,
        'Источники размеров',
        dimensionLines.skip(start).take(28).toList(),
      );
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(sheet), fit: pw.BoxFit.cover),
        ),
      );
    }
    final estimate = EstimateService.build(project, onlyFloor: floor);
    for (var start = 0; start < estimate.lines.length; start += 25) {
      final sheet = await _renderEstimate(
        project, estimate, start, floorName: floor.name,
      );
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(sheet), fit: pw.BoxFit.cover),
        ),
      );
    }
    final works = EstimateService.buildWork(project, onlyFloor: floor);
    for (var start = 0; start < works.lines.length; start += 25) {
      final sheet = await _renderEstimate(
        project,
        works,
        start,
        floorName: floor.name,
        title: 'Смета работ',
      );
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pw.MemoryImage(sheet), fit: pw.BoxFit.cover),
        ),
      );
    }

    return doc.save();
  }

  static Future<Uint8List> _renderReviewSheet(
    MeasureProject project,
    String title,
    List<String> lines,
  ) async {
    const size = Size(1240, 1754);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    _text(canvas, project.name, const Offset(70, 60), 19, FontWeight.w600);
    _text(canvas, title, const Offset(70, 115), 34, FontWeight.w800);
    _text(
      canvas,
      'Расхождения проверяются на объекте; план не исправляется автоматически.',
      const Offset(70, 165),
      16,
      FontWeight.w400,
    );
    var y = 230.0;
    for (final line in lines) {
      _text(canvas, line, Offset(70, y), 18, FontWeight.w500, maxWidth: 1100);
      y += 55;
    }
    return _toPng(recorder, size);
  }

  static Future<Uint8List> _renderSummary(
    MeasureProject project,
    FloorPlan floor,
    int pathCount,
  ) async {
    const size = Size(1240, 1754);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final faces = GeometryService.roomFaces(floor);
    final totalArea = faces.fold<double>(0, (s, f) => s + f.areaM2);
    final totalWalls = faces.fold<double>(
      0,
      (s, f) => s + GeometryService.roomNetWallAreaM2(floor, f),
    );

    _text(canvas, 'ОБМЕРНЫЙ ПЛАН', const Offset(80, 80), 42, FontWeight.w900);
    _text(canvas, project.name, const Offset(80, 145), 34, FontWeight.w800);
    _text(
      canvas,
      floor.name,
      const Offset(80, 198),
      24,
      FontWeight.w600,
      color: const Color(0xFF5C6570),
    );
    if (project.address.isNotEmpty)
      _text(
        canvas,
        project.address,
        const Offset(80, 240),
        20,
        FontWeight.w400,
        color: const Color(0xFF747D88),
      );

    var y = 320.0;
    final metrics = [
      ['Помещений', '${faces.length}'],
      ['Площадь пола', '${totalArea.toStringAsFixed(2)} м²'],
      ['Чистая площадь стен', '${totalWalls.toStringAsFixed(2)} м²'],
      ['Стен / сегментов', '${floor.walls.length}'],
      ['Высота по умолчанию', '${floor.defaultHeightMm.round()} мм'],
      ['Электроточек', '${floor.electricalPoints.length}'],
      ['Кабельные трассы 3D / линии 2D', '$pathCount / ${floor.electricalRuns.length}'],
    ];
    for (final m in metrics) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(80, y, 1080, 86),
          const Radius.circular(18),
        ),
        Paint()..color = const Color(0xFFF3F5F8),
      );
      _text(
        canvas,
        m[0],
        Offset(110, y + 24),
        22,
        FontWeight.w500,
        color: const Color(0xFF656D78),
      );
      _textRight(canvas, m[1], Offset(1130, y + 24), 24, FontWeight.w800);
      y += 104;
    }

    y += 28;
    _text(canvas, 'Экспликация помещений', Offset(80, y), 28, FontWeight.w800);
    y += 48;
    for (var i = 0; i < faces.length; i++) {
      final f = faces[i];
      final meta = floor.roomMetaByKey(f.key);
      _text(
        canvas,
        '${i + 1}. ${meta?.name ?? 'Помещение ${i + 1}'}',
        Offset(90, y),
        20,
        FontWeight.w600,
      );
      _textRight(
        canvas,
        '${f.areaM2.toStringAsFixed(2)} м²',
        Offset(1130, y),
        20,
        FontWeight.w700,
      );
      y += 38;
      if (y > 1600) break;
    }

    _text(
      canvas,
      'Создано в приложении «Замер» v1.1',
      const Offset(80, 1680),
      16,
      FontWeight.w400,
      color: const Color(0xFF8A919B),
    );
    return _toPng(recorder, size);
  }

  static Future<Uint8List> _renderPlan(
    MeasureProject project,
    FloorPlan floor,
  ) async {
    const size = Size(1754, 1240);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    _text(
      canvas,
      '${project.name} • ${floor.name}',
      const Offset(60, 42),
      28,
      FontWeight.w800,
    );
    _text(
      canvas,
      'Общий план с толщиной стен и перегородками',
      const Offset(60, 83),
      18,
      FontWeight.w400,
      color: const Color(0xFF6B7480),
    );

    const rect = Rect.fromLTWH(60, 130, 1634, 1030);
    _paintFloorInto(canvas, floor, rect);
    return _toPng(recorder, size);
  }

  static Future<Uint8List> _renderRoom(
    MeasureProject project,
    FloorPlan floor,
    RoomFace face,
  ) async {
    const size = Size(1240, 1754);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final meta = floor.roomMetaByKey(face.key)!;
    final wallArea = GeometryService.roomNetWallAreaM2(floor, face);
    final h = GeometryService.roomHeightMm(floor, face);
    final runs = GeometryService.elevationRuns(floor, face);

    _text(
      canvas,
      project.name,
      const Offset(70, 55),
      18,
      FontWeight.w600,
      color: const Color(0xFF6B7480),
    );
    _text(canvas, meta.name, const Offset(70, 95), 36, FontWeight.w900);
    _textRight(
      canvas,
      '${face.areaM2.toStringAsFixed(2)} м²',
      const Offset(1170, 105),
      28,
      FontWeight.w800,
      color: const Color(0xFF1769E8),
    );

    final rows = [
      ['Высота', '${h.round()} мм'],
      ['Периметр', '${face.perimeterM.toStringAsFixed(2)} м'],
      ['Чистая площадь стен', '${wallArea.toStringAsFixed(2)} м²'],
      [
        'Плинтус',
        '${GeometryService.roomSkirtingM(floor, face).toStringAsFixed(2)} м',
      ],
      ['Количество стен', '${runs.length}'],
      ['Пирог пола', '${meta.floorBuildUpMm.toStringAsFixed(1)} мм'],
      ['Пирог стен', '${meta.wallBuildUpMm.toStringAsFixed(1)} мм'],
      [
        'Чистовая высота',
        '${(h - meta.floorBuildUpMm - meta.ceiling.dropMm).toStringAsFixed(1)} мм',
      ],
    ];
    var y = 175.0;
    for (final r in rows) {
      _text(
        canvas,
        r[0],
        Offset(80, y),
        19,
        FontWeight.w500,
        color: const Color(0xFF68717D),
      );
      _textRight(canvas, r[1], Offset(1160, y), 20, FontWeight.w700);
      y += 42;
    }

    y += 28;
    _text(canvas, 'Материалы', Offset(70, y), 26, FontWeight.w800);
    y += 44;
    final estimates = EstimateService.roomMaterials(project, floor, face, meta);
    for (final e in estimates.take(10)) {
      _text(canvas, e.name, Offset(80, y), 18, FontWeight.w600);
      final right =
          '${e.quantity.toStringAsFixed(e.quantity >= 100 ? 0 : 2)} ${e.unit}${e.packages != null ? ' • ${e.packages} ${e.packageLabel ?? 'уп.'}' : ''}';
      _textRight(canvas, right, Offset(1160, y), 18, FontWeight.w700);
      y += 37;
    }

    y += 24;
    _text(canvas, 'Развёртки стен', Offset(70, y), 26, FontWeight.w800);
    y += 44;
    for (var i = 0; i < runs.length && i < 10; i++) {
      final run = runs[i];
      final openings = run.edges.fold<int>(
        0,
        (sum, edge) =>
            sum + (floor.wallById(edge.wallId)?.openings.length ?? 0),
      );
      final label = run.isCurved
          ? 'Радиусная стена ${String.fromCharCode(65 + i)}'
          : 'Стена ${String.fromCharCode(65 + i)}';
      _text(canvas, label, Offset(80, y), 18, FontWeight.w700);
      final radius = run.isCurved && run.radiusMm != null
          ? ' • R ${run.radiusMm!.round()}'
          : '';
      _textRight(
        canvas,
        '${run.lengthMm.round()} × ${h.round()} мм$radius • проёмов $openings',
        Offset(1160, y),
        18,
        FontWeight.w600,
      );
      y += 35;
    }

    if (meta.notes.trim().isNotEmpty) {
      y += 24;
      _text(canvas, 'Заметки', Offset(70, y), 24, FontWeight.w800);
      y += 36;
      _text(
        canvas,
        meta.notes.trim(),
        Offset(80, y),
        17,
        FontWeight.w400,
        maxWidth: 1080,
      );
    }

    return _toPng(recorder, size);
  }

  static Future<Uint8List> _renderEngineering(
    MeasureProject project,
    FloorPlan floor,
    List<RoomFace> faces,
    int start,
  ) async {
    const size = Size(1240, 1754);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    _text(
      canvas,
      '${project.name} • ${floor.name}',
      const Offset(70, 55),
      18,
      FontWeight.w600,
    );
    _text(
      canvas,
      'Потолки и тёплый пол',
      const Offset(70, 105),
      35,
      FontWeight.w800,
    );
    var y = 180.0;
    for (var i = 0; i < faces.length; i++) {
      final face = faces[i];
      final meta = floor.roomMetaByKey(face.key);
      if (meta == null) continue;
      final ceiling = meta.ceiling;
      final heating = EngineeringService.warmFloor(face, meta.heating);
      final finish = switch (ceiling.finish) {
        'stretch' => 'Натяжной',
        'drywall' => 'ГКЛ',
        _ => 'Покраска',
      };
      final zoneArea = ceiling.zones.fold<double>(
        0,
        (sum, zone) => sum + EngineeringService.zoneAreaM2(face, zone),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(70, y, 1100, 124),
          const Radius.circular(14),
        ),
        Paint()..color = const Color(0xFFF2F5F5),
      );
      _text(
        canvas,
        '${start + i + 1}. ${meta.name}',
        Offset(90, y + 10),
        20,
        FontWeight.w800,
        maxWidth: 850,
      );
      _text(
        canvas,
        '$finish • ${face.areaM2.toStringAsFixed(2)} м² • '
        'низ ${(GeometryService.roomHeightMm(floor, face) - ceiling.dropMm).round()} мм',
        Offset(90, y + 42),
        18,
        FontWeight.w500,
      );
      _text(
        canvas,
        'Зоны ${zoneArea.toStringAsFixed(2)} м² • '
        'тёплый пол ${heating.areaM2.toStringAsFixed(2)} м² • '
        '${heating.pipeM.toStringAsFixed(1)} м / ${heating.circuits} конт.',
        Offset(90, y + 72),
        18,
        FontWeight.w500,
      );
      y += 138;
    }
    if (start == 0) {
      y += 20;
      _text(canvas, 'Инженерные трассы', Offset(70, y), 26, FontWeight.w800);
      y += 50;
      for (final entry in EngineeringService.routeLengths(floor).entries) {
        _text(canvas, entry.key.label, Offset(90, y), 19, FontWeight.w500);
        _textRight(
          canvas,
          '${entry.value.toStringAsFixed(2)} м',
          Offset(1150, y),
          19,
          FontWeight.w700,
        );
        y += 36;
      }
    }
    return _toPng(recorder, size);
  }

  static Future<Uint8List> _renderEstimate(
    MeasureProject project,
    ProjectEstimate estimate,
    int start, {
    required String floorName,
    String title = 'Смета материалов',
  }) async {
    const size = Size(1240, 1754);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    _text(canvas, project.name, const Offset(70, 60), 19, FontWeight.w600);
    _text(canvas, title, const Offset(70, 105), 36, FontWeight.w800);
    _text(
      canvas,
      '$floorName • Только этот этаж • Позиции без цены отмечены отдельно',
      const Offset(70, 160),
      17,
      FontWeight.w400,
    );
    var y = 230.0;
    for (final line in estimate.lines.skip(start).take(25)) {
      _text(
        canvas,
        line.name,
        Offset(70, y),
        17,
        FontWeight.w600,
        maxWidth: 640,
      );
      _textRight(
        canvas,
        '${line.quantity.toStringAsFixed(2)} ${line.unit}',
        Offset(900, y),
        17,
        FontWeight.w500,
      );
      _textRight(
        canvas,
        line.unitPrice == 0 ? '—' : '${line.total.toStringAsFixed(2)} ₽',
        Offset(1160, y),
        17,
        FontWeight.w700,
      );
      y += 51;
    }
    if (start + 25 >= estimate.lines.length) {
      _text(
        canvas,
        'Итого по оценённым позициям',
        const Offset(70, 1600),
        22,
        FontWeight.w800,
      );
      _textRight(
        canvas,
        '${estimate.pricedTotal.toStringAsFixed(2)} ₽',
        const Offset(1160, 1600),
        22,
        FontWeight.w800,
      );
      _text(
        canvas,
        'Без цены: ${estimate.unpricedCount} позиций',
        const Offset(70, 1645),
        17,
        FontWeight.w500,
      );
    }
    return _toPng(recorder, size);
  }

  static const _rowsPerPage = 11;

  /// One journal row per physical cable. Never add legacy drawing lengths
  /// to 3D lengths, even if a cable references both representations.
  static Future<Uint8List> _renderCableJournal(
    FloorPlan floor,
    ElectricalCableJournal journal,
    int start,
  ) async {
    const size = Size(1240, 1754);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    void label(String text, double x, double y, double font, double width,
        {FontWeight weight = FontWeight.w500}) {
      final painter = TextPainter(
        text: TextSpan(
          text: text.replaceAll(RegExp(r'\s+'), ' '),
          style: TextStyle(
            fontSize: font, fontWeight: weight, color: const Color(0xFF171A1F),
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: width);
      painter.paint(canvas, Offset(x, y));
      painter.dispose();
    }
    String meters(double? mm) => mm == null
        ? '—' : (mm / 1000).toStringAsFixed(3).replaceAll('.', ',');
    final totals = journal.totals;
    final page = 1 + start ~/ _rowsPerPage;
    final pages = (journal.rows.length / _rowsPerPage).ceil();
    label(floor.name, 70, 50, 20, 850);
    label('$page / $pages', 1040, 50, 20, 140);
    label('Кабельный журнал', 70, 94, 38, 1100, weight: FontWeight.w800);
    label('Кабелей ${totals.cableCount}   •   3D-трасс ${journal.routedPathIds.length}'
        '   •   Без трассы ${totals.unknownRouteCount}'
        '   •   Проверить ${totals.invalidRouteCount}', 70, 159, 21, 1100);
    label('Цепь и точки', 70, 235, 21, 535);
    label('Длина, м', 645, 235, 21, 160);
    label('Запас, м', 816, 235, 21, 160);
    label('С запасом, м', 991, 235, 21, 184);
    var y = 282.0;
    for (final row in journal.rows.skip(start).take(_rowsPerPage)) {
      canvas.drawLine(Offset(70, y - 10), Offset(1170, y - 10),
          Paint()..color = const Color(0xFFC9D2D8));
      label(row.circuitName, 70, y, 22, 545, weight: FontWeight.w700);
      label('${row.fromLabel} — ${row.toLabel}', 70, y + 30, 20, 545);
      final status = switch (row.status) {
        CableJournalStatus.noRoute => 'Трасса не задана',
        CableJournalStatus.invalidRoute => 'Проверить геометрию',
        CableJournalStatus.measuredRoute => row.reserveMm == null
            ? 'Запас не задан' : 'По данным модели',
      };
      label('${row.cable.id}   /   ${row.cable.route3dId ?? "—"}', 70, y + 61, 17, 540);
      label(meters(row.geometricMm), 645, y, 23, 164);
      label(meters(row.reserveMm), 816, y, 23, 164);
      label(meters(row.withReserveMm), 991, y, 23, 184);
      label(status, 645, y + 34, 19, 518);
      y += 111;
    }
    label('Длины указаны по каждому кабелю. Общая трасса учитывается один раз в числе трасс.',
        70, 1550, 20, 1100);
    label('Линии 2D исключены из журнала. Прочерк означает отсутствие расчётного значения.',
        70, 1591, 20, 1100);
    label('Данные модели требуют проверки на объекте.', 70, 1645, 20, 1100);
    return _toPng(recorder, size);
  }

  static Future<Uint8List> _renderElectrical(
    MeasureProject project,
    FloorPlan floor,
    Set<String> paths,
  ) async {
    const size = Size(1754, 1240);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    _text(
      canvas,
      '${project.name} • ${floor.name}',
      const Offset(60, 42),
      28,
      FontWeight.w800,
    );
    _text(
      canvas,
      'План электрики',
      const Offset(60, 83),
      20,
      FontWeight.w600,
      color: const Color(0xFF6B7480),
    );

    const rect = Rect.fromLTWH(60, 130, 1180, 1030);
    final points = <math.Point<double>>[];
    for (final n in floor.nodes) points.add(math.Point(n.xMm, n.yMm));
    for (final e in floor.electricalPoints)
      points.add(math.Point(e.xMm, e.yMm));
    final network = floor.electricalNetwork;
    if (network != null) {
      for (final route in network.routes3d) {
        if (paths.contains(route.id)) {
          for (final v in route.vertices) {
            points.add(math.Point(v.xMm, v.yMm));
          }
        }
      }
    }
    if (points.isNotEmpty) {
      var minX = points.first.x,
          maxX = points.first.x,
          minY = points.first.y,
          maxY = points.first.y;
      for (final p in points.skip(1)) {
        minX = math.min(minX, p.x);
        maxX = math.max(maxX, p.x);
        minY = math.min(minY, p.y);
        maxY = math.max(maxY, p.y);
      }
      final spanX = math.max(1000.0, maxX - minX + 700);
      final spanY = math.max(1000.0, maxY - minY + 700);
      final scale = math.min(rect.width / spanX, rect.height / spanY);
      final origin =
          rect.center -
          Offset(((minX + maxX) / 2) * scale, ((minY + maxY) / 2) * scale);
      canvas.save();
      canvas.clipRect(rect);
      // The painter clips physical routes in local coordinates.
      canvas.translate(rect.left, rect.top);
      ElectricalPlanPainter(
        floor: floor,
        show3dRoutes: paths.isNotEmpty,
        scale: scale,
        origin: origin - rect.topLeft,
      ).paint(canvas, rect.size);
      canvas.restore();
    }

    final counts = <String, int>{};
    for (final e in floor.electricalPoints)
      counts[e.type.label] = (counts[e.type.label] ?? 0) + 1;
    var y = 150.0;
    _text(
      canvas,
      'Ведомость точек',
      const Offset(1290, 145),
      22,
      FontWeight.w800,
    );
    y += 42;
    for (final e in counts.entries) {
      _text(canvas, e.key, Offset(1290, y), 17, FontWeight.w500);
      _textRight(canvas, '${e.value}', Offset(1680, y), 17, FontWeight.w800);
      y += 32;
    }
    y += 22;
    _text(canvas, '3D-трасс  ${paths.length}', Offset(1290, y), 22, FontWeight.w800);
    y += 42;
    _text(canvas, 'Линии 2D • отдельно', Offset(1290, y), 20, FontWeight.w800);
    y += 40;
    final totals = <String, double>{};
    final byId = {for (final e in floor.electricalPoints) e.id: e};
    for (final run in floor.electricalRuns) {
      final a = byId[run.startPointId];
      final b = byId[run.endPointId];
      if (a == null || b == null) continue;
      final base = run.routeMode == 'orthogonal'
          ? (a.xMm - b.xMm).abs() + (a.yMm - b.yMm).abs()
          : math.sqrt(math.pow(a.xMm - b.xMm, 2) + math.pow(a.yMm - b.yMm, 2));
      final meters = base / 1000 * (1 + run.reservePct / 100);
      totals[run.cable] = (totals[run.cable] ?? 0) + meters;
    }
    for (final e in totals.entries) {
      _text(canvas, e.key, Offset(1290, y), 16, FontWeight.w500, maxWidth: 280);
      _textRight(
        canvas,
        '${e.value.toStringAsFixed(1)} м',
        Offset(1680, y),
        16,
        FontWeight.w800,
      );
      y += 36;
    }
    return _toPng(recorder, size);
  }

  static void _paintFloorInto(Canvas canvas, FloorPlan floor, Rect rect) {
    if (floor.nodes.isEmpty) return;
    var minX = floor.nodes.first.xMm;
    var maxX = floor.nodes.first.xMm;
    var minY = floor.nodes.first.yMm;
    var maxY = floor.nodes.first.yMm;
    for (final n in floor.nodes.skip(1)) {
      minX = math.min(minX, n.xMm);
      maxX = math.max(maxX, n.xMm);
      minY = math.min(minY, n.yMm);
      maxY = math.max(maxY, n.yMm);
    }
    final spanX = math.max(1000.0, maxX - minX + 1000);
    final spanY = math.max(1000.0, maxY - minY + 1000);
    final scale = math.min(rect.width / spanX, rect.height / spanY);
    final cx = (minX + maxX) / 2;
    final cy = (minY + maxY) / 2;
    final origin = rect.center - Offset(cx * scale, cy * scale);
    canvas.save();
    canvas.clipRect(rect);
    FloorPlanPainter(
      floor: floor,
      mmToPx: scale,
      origin: origin,
      showNodes: false,
      showDimensions: true,
    ).paint(canvas, rect.size);
    canvas.restore();
  }

  static Future<Uint8List> _toPng(
    ui.PictureRecorder recorder,
    Size size,
  ) async {
    final picture=recorder.endRecording();
    try{
      final image=await picture.toImage(size.width.round(),size.height.round());
      try{
        final data=await image.toByteData(format:ui.ImageByteFormat.png);
        return data!.buffer.asUint8List();
      }finally{image.dispose();}
    }finally{picture.dispose();}
  }

  static void _text(
    Canvas canvas,
    String text,
    Offset p,
    double size,
    FontWeight weight, {
    Color color = const Color(0xFF171A1F),
    double maxWidth = 1000,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: size,
          fontWeight: weight,
          height: 1.3,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 6,
    )..layout(maxWidth: maxWidth);
    tp.paint(canvas, p);
  }

  static void _textRight(
    Canvas canvas,
    String text,
    Offset p,
    double size,
    FontWeight weight, {
    Color color = const Color(0xFF171A1F),
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(color: color, fontSize: size, fontWeight: weight),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(p.dx - tp.width, p.dy));
  }
}

import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_job.dart';
import 'package:zamer_app/services/electrical_photos.dart';
import 'package:zamer_app/widgets/electrical_rack.dart';
import 'package:zamer_app/widgets/electrical_interactive.dart';
import 'electrical_automation_p42_test.dart' show example;
void main(){
  test('P43 photo survives cache removal, caption, floor edits and reload',()async{
    final f=example();
    final dir=await Directory.systemTemp.createTemp('site-');
    addTearDown(()=>dir.delete(recursive:true));
    final archive=SiteArchive(dir);
    final old=PhotoTarget.options(ElectricalJob(f)).firstWhere((e)=>e.key.startsWith('c:'));
    final temp=File('${dir.path}/cache.png');
    final bytes=base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
    await temp.writeAsBytes(bytes);
    await archive.prepare(old);
    await archive.importFile(XFile(temp.path));
    await temp.delete();
    final p=(await archive.list()).single;
    expect(p.matches(old),isTrue);
    expect(await p.file.readAsBytes(),bytes);
    await archive.write(p.meta,{...p.data,'note':'До штукатурки'});
    f.electricalNetwork!.cables.first.cableSpec='Редакция';
    final after=PhotoTarget.options(ElectricalJob(f)).firstWhere((e)=>e.key==old.key);
    final saved=(await SiteArchive(dir).list()).single;
    expect(saved.matches(after),isFalse);
    expect(saved.note,'До штукатурки');
    expect(await archive.pending.exists(),isFalse);
  });
  test('P43 master affects only selected lights and cannot override breaker',(){
    final f=example(),group=f.lightGroups.first;
    f.electricalPoints.add(ElectricalPoint(id:'master',type:ElectricalPointType.switchPoint,xMm:10,yMm:10));
    f.electricalDesignDraft!.masters['master']=[group.id];
    final rack=RackSession(f);
    rack.disabledMasters.add('master');
    expect(rack.cut,group.lightIds.toSet());
    expect(rack.live,contains('r1'));
    final i=rack.din.lines.indexWhere((l)=>l.pointIds.contains(group.lightIds.first));
    rack.toggle(i);
    rack.disabledMasters.clear();
    expect(rack.cut,containsAll(group.lightIds));
  });
  testWidgets('P43 box keeps project cable numbers in focused splice',(t)async{
    final n=example().electricalNetwork!;
    final b=n.terminals.last.junctionPointId;
    final terms=n.terminals.where((v)=>v.junctionPointId==b).toList();
    final wires=n.cables.where((c)=>c.fromPointId==b||c.toPointId==b).toList();
    final numbers={for(final (i,c) in n.cables.indexed)c.id:'К${i+1}'};
    await t.pumpWidget(MaterialApp(home:Scaffold(body:SizedBox(width:306,child:SingleChildScrollView(
      child:BoxTrace(cables:wires,terminals:terms,numbers:numbers,name:(c)=>c.description))))));
    final k=find.byKey(ValueKey('box-contact-${terms.first.id}'));
    await t.ensureVisible(k);await t.pumpAndSettle();
    await t.tap(k);await t.pumpAndSettle();
    for(final r in terms.first.members){
      expect(find.textContaining('${numbers[r.cableId]} · жила ${r.coreId}'),findsWidgets);
    }
    expect(t.takeException(),isNull);
  });
  testWidgets('P43 board overview opens the selected circuit',(t)async{
    t.view.physicalSize=const Size(340,750);
    t.view.devicePixelRatio=1;
    addTearDown(t.view.resetPhysicalSize);addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(ElectricalLabApp(floor:example(),onChanged:()async{fail('save');}));
    await t.pumpAndSettle();
    for(final id in ['electrical-view-board','guide-line-0']){
      final k=find.byKey(ValueKey(id));
      await t.ensureVisible(k);await t.pumpAndSettle();
      await t.tap(k);await t.pumpAndSettle();
    }
    expect(find.byKey(const ValueKey('path-all')),findsOneWidget);
    expect(t.takeException(),isNull);
  });
}
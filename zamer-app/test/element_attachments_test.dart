import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/widgets/element_attachments.dart';
import 'package:zamer_app/services/project_backup_service.dart';

void main() {
  testWidgets('a note belongs to its element and survives a reload', (tester) async {
    final floor = FloorPlan(id:'f',name:'Этаж');
    var saves=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:ElementAttachments(
        floor, 'wall:a', 'Стена 1', () async { saves++; }))));
    await tester.tap(find.text('Приложения'));
    await tester.pumpAndSettle();
    expect(find.text('Снять'),findsOneWidget);
    expect(find.text('Галерея'),findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('element-note')),'Вывод на высоте 930 мм');
    await tester.tap(find.byKey(const ValueKey('save-attachments')));
    await tester.pumpAndSettle();
    expect(saves,1);
    final copy = FloorPlan.fromJson(floor.toJson());
    expect(copy.attachments['wall:a']!.notes, 'Вывод на высоте 930 мм');
    expect(copy.attachments['object:a'], isNull);
    await tester.tap(find.text('Приложения'));
    await tester.pumpAndSettle();
    expect(find.text('Вывод на высоте 930 мм'),findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(saves,1);
  });

  test('portable project keeps photos and captions separate after undo', () async {
    final root = await Directory.systemTemp.createTemp('zamer_files');
    addTearDown(()=>root.delete(recursive:true));
    final snap=await File('${root.path}/a.jpg').writeAsBytes([1,2,3]);
    final floor=FloorPlan(id:'f',name:'Этаж');
    final before=FloorPlan.fromJson(floor.toJson());
    floor.attachments['wall:1']=ElementFiles(notes:'Труба',paths:[snap.path],captions:['От угла 230']);
    floor.attachments['object:1']=ElementFiles(notes:'Диван');
    floor.roomMetas.add(RoomMeta(id:'r',faceKey:'face',name:'Спальня',
      photoPaths:[snap.path],photoCaptions:['Окно']));
    final current=FloorPlan.fromJson(floor.toJson());
    floor.restoreFrom(before);
    expect(floor.attachments,isEmpty);
    floor.restoreFrom(current);
    final source=MeasureProject(id:'p',name:'Замер',floors:[floor]);
    final bytes=await ProjectBackupService.encodePortable(source);
    await snap.delete();
    final archive=ProjectBackupService.decodePortable(bytes);
    final restored=(await archive.importAsCopy('new', root)).floors.single;
    final wall=restored.attachments['wall:1']!;
    expect(wall.notes,'Труба');
    expect(wall.captions,['От угла 230']);
    expect(await File(wall.photoPaths.single).readAsBytes(),[1,2,3]);
    expect(restored.attachments['object:1']!.notes,'Диван');
    expect(restored.roomMetas.single.photoCaptions,['Окно']);
    expect(restored.roomMetas.single.photoPaths.single,isNot(wall.photoPaths.single));
  });
}

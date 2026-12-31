import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/apt150.dart';
import 'package:zamer_app/services/project_backup_service.dart';
import 'package:zamer_app/services/project_store.dart';
import 'package:zamer_app/services/placement.dart';
import 'package:zamer_app/widgets/element_attachments.dart';
import 'package:zamer_app/screens/planning_objects_screen.dart';

void main(){
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Portable copy preserves photos, labels and sound through file relocation',()async{
    final dir=await Directory.systemTemp.createTemp('site-journal');
    addTearDown(()=>dir.delete(recursive:true));
    final photo=await File('${dir.path}/pic.png').writeAsBytes([1,2,3]);
    final audio=await File('${dir.path}/voice.m4a').writeAsBytes([8,7,6,5]);
    final project=Apt150.create();
    final floor=project.floors.first;
    final id='wall:${floor.walls.first.id}';
    floor.attachments[id]=ElementFiles(notes:'Провод',paths:[photo.path],captions:['Щит'],audio:[audio.path]);
    final bytes=await ProjectBackupService.encodePortable(project);
    await audio.delete();await photo.delete();
    final restored=await ProjectBackupService.decodePortable(bytes).importAsCopy('test-id',dir);
    final clip=restored.floors.first.attachments[id]!;
    expect(clip.captions.single,'Щит');
    expect(File(clip.photoPaths.single).readAsBytesSync(),[1,2,3]);
    expect(clip.audio.single,endsWith('.m4a'));
    expect(File(clip.audio.single).readAsBytesSync(),[8,7,6,5]);
  });
  test('Restore a large furnished project when the primary record is truncated',()async{
    final data=Apt150.create();
    final f=data.floors.first;
    final template=f.planObjects.first;
    for(int i=0;i<350;i++){
      f.planObjects.add(PlanObject.fromJson({...template.toJson(),'id':'piece-$i','bundle':'row-${i~/10}','finish':'oak','pinned':true}));
    }
    SharedPreferences.setMockInitialValues({'zamer_projects_v3':'[','zamer_projects_v3_backup':jsonEncode([data.toJson()])});
    final store=ProjectStore();
    final result=await store.loadWithStatus();
    expect(result.recovered,isTrue);
    final restored=result.projects.single.floors.first;
    expect(members(restored,restored.planObjects.last).length,10);
    await store.save(result.projects);
    final latest=await store.loadWithStatus();
    expect(latest.recovered,isFalse);
    expect(latest.projects.single.floors.first.planObjects.last.finish,'oak');
  });
  testWidgets('Apartment journal searches attached captions and notes',(tester)async{
    final project=Apt150.create();
    final f=project.floors.first;
    f.attachments['wall:${f.walls.first.id}']=ElementFiles(notes:'Кабель от щита');
    await tester.pumpWidget(MaterialApp(home:SiteJournal(project,()async{})));
    await tester.enterText(find.byType(TextField),'ЩИТА');
    await tester.pumpAndSettle();
    expect(find.text('Кабель от щита'),findsOneWidget);
    await tester.enterText(find.byType(TextField),'ничего нет');
    await tester.pumpAndSettle();
    expect(find.text('Кабель от щита'),findsNothing);
  });
  testWidgets('Rotation handle changes angle and commits a single action; pin survives', (tester)async{
    final f=FloorPlan(id:'A',name:'A');
    final o=PlanObject(id:'desk',type:PlanObjectType.furniture,xMm:0,yMm:0);
    f.planObjects.add(o);
    final cmd=ValueNotifier<String?>(null);
    var saves=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:PlanningObjectsScreen(floor:f,embedded:true,livePlan:false,fanCommand:cmd,onChanged:()async{saves++;}))));
    await tester.pump();
    cmd.value='1:pick:desk';
    await tester.pump();
    final handle=find.byKey(const ValueKey('rotation-handle'));
    expect(handle,findsOneWidget);
    await tester.tap(handle);
    await tester.pump();
    expect(o.rotationDeg,15);
    expect(saves,1);
    cmd.value='2:pin';
    await tester.pump();
    cmd.value='3:cw';
    await tester.pump();
    expect(o.rotationDeg,15);
    expect(o.pinned,isTrue);
    await tester.pumpWidget(const SizedBox());
    cmd.dispose();
  });
}

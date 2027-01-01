import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/design_system/zamer_master_theme.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/master_equipment_screen.dart';
import 'package:zamer_app/screens/planning_objects_screen.dart';
import 'package:zamer_app/screens/recovered_project_workspace_screen.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/precision_plan.dart';
import 'package:zamer_app/widgets/workspace_master_header.dart';
import 'package:zamer_app/widgets/zamer_ui_kit_v2.dart';

Finder _key(String name)=>find.byKey(ValueKey(name));

Future<FloorPlan> _workspace(WidgetTester tester)async{
  tester.view.physicalSize=const Size(430,1000);
  tester.view.devicePixelRatio=1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  final floor=PrecisionPlan.preview(FloorPlan(id:'f',name:'Этаж'),
      PlanEdit.room,[0,0,5000,4000,100,0]);
  GeometryService.syncRoomMetadata(floor);
  final center=GeometryService.roomFaces(floor).single.centroid;
  floor.planObjects.add(PlanObject(
    id:'existing-chair',label:'Первый предмет',catalogId:'chair',
    type:PlanObjectType.furniture,xMm:center.x,yMm:center.y,
    widthMm:500,depthMm:500,heightMm:900,
  ));
  final project=MeasureProject(id:'p',name:'Квартира',floors:[floor]);
  await tester.pumpWidget(MaterialApp(theme:ZamerMasterTheme.dark,
    home:RecoveredProjectWorkspaceScreen(
      project:project,floor:floor,onChanged:()async{},
    ),
  ));
  await tester.pumpAndSettle();
  await tester.tap(_key('kit-v2-domain-2'));
  await tester.pumpAndSettle();
  return floor;
}

ZamerKitFan _fan(WidgetTester tester)=>
    tester.widget<ZamerKitFan>(_key('zamer-native-v2-fan'));

Future<void> _select(WidgetTester tester,PlanObject object)async{
  final viewport=tester.widget<PlanningObjectsScreen>(
      find.byType(PlanningObjectsScreen)).sharedViewport!.value!;
  final canvas=_key('planning-objects-canvas');
  final point=viewport.worldToScreen(
      Offset(object.xMm,object.yMm),tester.getSize(canvas));
  await tester.tapAt(tester.getTopLeft(canvas)+point);
  await tester.pumpAndSettle();
}

void _selected(WidgetTester tester,String label){
  expect(_fan(tester).contextId,startsWith('objects.object.selected'));
  expect(_fan(tester).second.id,'delete');
  expect(_fan(tester).second.enabled,isTrue);
  expect(_fan(tester).outer.map((c)=>c.id),containsAll(['rotate','duplicate']));
  expect(_key('floating-object-inspector'),findsNothing, reason: label);
  expect(_fan(tester).outer.map((c)=>c.id),contains('properties'));
}

Offset _position(WidgetTester tester,PlanObject object){
  final viewport=tester.widget<PlanningObjectsScreen>(
      find.byType(PlanningObjectsScreen)).sharedViewport!.value!;
  final canvas=_key('planning-objects-canvas');
  return tester.getTopLeft(canvas)+viewport.worldToScreen(
      Offset(object.xMm,object.yMm),tester.getSize(canvas));
}

void main(){
  testWidgets('Back collapses fan, clears selection and returns through visited layers one step at a time',(tester)async{
    final floor=await _workspace(tester);
    Future<void> back()async{
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
    }
    await _select(tester,floor.planObjects.single);
    await tester.tap(_key('fan-expand'));
    await tester.pumpAndSettle();
    expect(_key('fan-collapse'),findsOneWidget);
    await back();
    expect(_key('fan-expand'),findsOneWidget);
    _selected(tester,'chair');
    await back();
    expect(_fan(tester).contextId,startsWith('objects.idle'));
    await tester.tap(_key('kit-v2-domain-1'));
    await tester.pumpAndSettle();
    await back();
    expect(_fan(tester).contextId,startsWith('objects.idle'));
    await back();
    expect(_fan(tester).contextId,startsWith('plan.'));
    expect(floor.planObjects,hasLength(1));
  });
  testWidgets('Back from fullscreen restores the same drawing',(tester)async{
    await _workspace(tester);
    await tester.tap(find.byTooltip('План во весь экран'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Вернуть панели'),findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_fan(tester).contextId,startsWith('objects.idle'));
    expect(find.byTooltip('План во весь экран'),findsOneWidget);
  });
  testWidgets('Hold without travel selects a batch, fine drag moves in mm and undoes once',(tester)async{
    final floor=await _workspace(tester);
    final o=floor.planObjects.single;
    final start=_position(tester,o);
    final x=o.xMm,y=o.yMm;
    await tester.longPressAt(start);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Снять выделение'),findsOneWidget);
    await tester.tap(find.byTooltip('Снять выделение'));
    await tester.pumpAndSettle();
    final finger=await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds:650));
    await finger.moveBy(const Offset(40,2));
    await tester.pump();
    expect(_key('move-readout'),findsOneWidget);
    expect(o.xMm,x+40);
    expect(o.yMm,y);
    await finger.moveBy(const Offset(20,0));
    await finger.up();
    await tester.pumpAndSettle();
    expect(o.xMm,x+60);
    expect(_key('move-readout'),findsNothing);
    await tester.tap(find.descendant(of:find.byType(ZWorkspaceHeader),
        matching:find.byTooltip('Отменить')));
    await tester.pumpAndSettle();
    expect(floor.planObjects.single.xMm,x);
  });

  testWidgets('Second finger rolls back an unfinished precise move',(tester)async{
    final floor=await _workspace(tester);
    final o=floor.planObjects.single;
    final start=_position(tester,o),x=o.xMm;
    final finger=await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds:650));
    await finger.moveBy(const Offset(35,0));
    await tester.pump();
    expect(o.xMm,x+35);
    final other=await tester.startGesture(start+const Offset(-70,0));
    await tester.pump();
    expect(o.xMm,x);
    await other.up();
    await finger.up();
    await tester.pumpAndSettle();
    expect(o.xMm,x);
    expect(_key('move-readout'),findsNothing);
  });

  testWidgets('object fan stays contextual after switching to another domain '
      'and back; deletion must be confirmed in the fan',(tester)async{
    final floor=await _workspace(tester);
    final object=floor.planObjects.single;
    await _select(tester,object);
    _selected(tester,object.label);
    await tester.tap(_key('kit-v2-domain-1'));
    await tester.pumpAndSettle();
    expect(_fan(tester).contextId,startsWith('floor.'));
    await tester.tap(_key('kit-v2-domain-2'));
    await tester.pumpAndSettle();
    // No repeat tap on the object is needed to restore its real context.
    _selected(tester,object.label);
    expect(floor.planObjects.single.id,object.id);

    await tester.tap(_key('fan-expand'));
    await tester.pumpAndSettle();
    expect(_key('fan-item-rotate'),findsOneWidget);
    expect(_key('fan-item-duplicate'),findsOneWidget);
    await tester.tap(_key('fan-item-rotate'));
    await tester.pumpAndSettle();
    expect(floor.planObjects.single.rotationDeg,90);
    _selected(tester,object.label);

    expect(find.byTooltip('Повернуть +15°'), findsNothing);
    for (final (command, angle) in [('ccw', 75), ('cw', 90)]) {
      await tester.tap(_key('fan-expand'));
      await tester.pumpAndSettle();
      expect(_key('fan-next-arc'),findsNothing);
      expect(_key('fan-item-photo'),findsNothing);
      expect(_key('fan-item-preview3d'),findsNothing);
      await tester.tap(_key('fan-item-$command'));
      await tester.pumpAndSettle();
      expect(floor.planObjects.single.rotationDeg, angle);
    }

    await tester.tap(_key('fan-item-delete'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog),findsNothing);
    expect(find.text('Точно?'),findsOneWidget);
    await tester.tap(_key('fan-quick-select'));
    await tester.pump(const Duration(seconds:4));
    await tester.pumpAndSettle();
    expect(floor.planObjects.single.id,object.id);
    _selected(tester,object.label);
    expect(tester.takeException(),isNull);
  });

  testWidgets('catalog insertion selects the new identity; actual project '
      'undo clears the missing selection instead of leaving a stale fan',
      (tester)async{
    final floor=await _workspace(tester);
    final oldId=floor.planObjects.single.id;
    await _select(tester,floor.planObjects.single);
    _selected(tester,'Первый предмет');

    await tester.tap(_key('fan-item-catalog'));
    await tester.pumpAndSettle();
    final catalog=find.byType(MasterEquipmentScreen);
    expect(catalog,findsOneWidget);
    final add=find.descendant(of:catalog,matching:find.byType(FilledButton))
        .hitTestable().first;
    // Two callbacks in the same frame must produce one object and one undo.
    final addItem = tester.widget<FilledButton>(add).onPressed!;
    await tester.tap(add);
    addItem();
    await tester.pumpAndSettle();
    expect(catalog,findsNothing);
    expect(floor.planObjects,hasLength(2));
    final added=floor.planObjects.singleWhere((o)=>o.id!=oldId);
    _selected(tester,added.label);
    expect(find.descendant(of:_key('floating-object-inspector'),
        matching:find.text('Первый предмет')),findsNothing);

    final undo=find.descendant(of:find.byType(ZWorkspaceHeader),
        matching:find.byTooltip('Отменить'));
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(floor.planObjects,hasLength(1));
    expect(floor.planObjects.single.id,oldId);
    expect(_key('floating-object-inspector'),findsNothing);
    expect(_fan(tester).contextId,startsWith('objects.idle'));
    expect(_fan(tester).second.enabled,isFalse);
    expect(_fan(tester).outer.map((c)=>c.id),isNot(contains('rotate')));

    // Re-selecting the actual survivor restores its own context.
    await _select(tester,floor.planObjects.single);
    _selected(tester,'Первый предмет');
    expect(tester.takeException(),isNull);
  });
}


import 'dart:convert';
import 'package:zamer_app/services/spoken_dimension.dart';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/measure_plan_tool.dart';
import 'package:zamer_app/screens/plan_editor_production_screen.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/estimate_service.dart';
import 'package:zamer_app/services/putty_takeoff.dart';

void main(){
  const lengthKey=ValueKey('wall-build-length-mm');
  const angleKey=ValueKey('wall-build-angle-deg');
  const exactKey=ValueKey('wall-build-exact-length');
  const nextKey=ValueKey('wall-build-next');

  Future<FloorPlan> openEntry(WidgetTester tester)async{
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor=FloorPlan(id:'f',name:'Обмер',nodes:[
      PlanNode(id:'start',xMm:0,yMm:0),
    ]);
    await tester.pumpWidget(MaterialApp(home:Scaffold(
      body:PlanEditorProductionScreen(
        nativeKitV2:true,livePlan:false,planTool:MeasurePlanTool.partition,
        floor:floor,onChanged:()async{},
        onOpenObjects:(){},onOpenReview:(){},onOpenPlanGeometry:(){},
      ),
    )));
    await tester.pumpAndSettle();
    final finder=find.byType(InteractiveViewer);
    final controller=tester.widget<InteractiveViewer>(finder).transformationController!;
    final point=MatrixUtils.transformPoint(controller.value,const Offset(16000,16000));
    await tester.tapAt(tester.getTopLeft(finder)+point);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(exactKey));
    await tester.pumpAndSettle();
    expect(find.textContaining('Стена 1 · от угла до угла'),findsOneWidget);
    return floor;
  }

  TextField field(WidgetTester tester,ValueKey key)=>
    tester.widget<TextField>(find.byKey(key));
  Future<void> imeNext(WidgetTester tester)async{
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
  }

  test('spoken Russian dimensions normalize units without guessing short numbers', () {
    for (final e in const {
      'три метра двадцать':3200, 'две тысячи восемьсот пятьдесят':2850,
      'ноль восемь метра':800, '3,2 м':3200, '3м20см':3200, '3.02 метра':3020,
      'восемьдесят миллиметров':80, 'один миллиметр':1, '2850':2850,
      'два метра пять сантиметров':2050, 'пять сантиметров семь мм':57,
      'Сто тысяч миллиметров.':100000,
    }.entries) {
      expect(SpokenDimension.parse(e.key), e.value, reason: e.key);
    }
    for (final s in ['','размер два', '80', 'три метра пять', 'минус пять метров',
        '0 мм', '100001 мм', '3 м или 4 м', '3 на 4', '3.5', '0,5 мм', '2 3 м',
        'один два', '3 м 200 см', 'двадцать тридцать', 'пять мм 3 м']) {
      expect(SpokenDimension.parse(s), isNull, reason: s);
    }
  });

  const channel = MethodChannel('ru.zamer/measure_voice');
  const mic = ValueKey('voice-length');
  void mockSpeech(Future<dynamic> Function(MethodCall) answer) {
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, answer);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  }

  testWidgets('speech needs confirmation, retry and Next, measured wall stays editable', (t) async {
    final answers = ['три', 'три метра двадцать'];
    mockSpeech((call) async {
      expect(call.method, 'dictateLength');
      return answers.removeAt(0);
    });
    final f = await openEntry(t);
    await t.tap(find.byTooltip('Засечь время ввода стен'));
    await t.pump();
    await t.tap(find.byKey(mic));
    await t.pumpAndSettle();
    expect(find.text('Уточните размер'), findsOneWidget);
    expect(find.text('Подставить'), findsNothing);
    await t.tap(find.text('Повторить'));
    await t.pumpAndSettle();
    expect(find.text('3200 мм'), findsOneWidget);
    expect(find.text('«три метра двадцать»'), findsOneWidget);
    await t.tap(find.text('Подставить'));
    await t.pumpAndSettle();
    expect(f.walls, isEmpty);
    expect(field(t,lengthKey).controller!.text, '3200');
    await t.tap(find.byKey(nextKey));
    await t.pumpAndSettle();
    expect(f.walls.single.typedInsideMm, 3200);
    expect(field(t,lengthKey).controller!.text, isEmpty);
    await t.tap(find.text('К плану').last);
    await t.pumpAndSettle();
    expect(find.textContaining('голосом 1'), findsOneWidget);
  });

  testWidgets('cancellation and missing recognizer preserve manual text and geometry', (t) async {
    var calls = 0;
    mockSpeech((_) async {
      if (++calls == 1) return null;
      throw PlatformException(code:'UNAVAILABLE');
    });
    final f = await openEntry(t);
    await t.enterText(find.byKey(lengthKey), '80');
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byKey(mic));
      await t.pumpAndSettle();
      expect(field(t,lengthKey).controller!.text, '80');
      expect(f.walls, isEmpty);
    }
    expect(find.textContaining('Голосовой ввод недоступен'), findsOneWidget);
    await t.tap(find.byKey(nextKey));
    await t.pumpAndSettle();
    expect(f.walls.single.typedInsideMm, 80);
  });

  testWidgets('white CAD IME Next keeps the same sheet and angle, measures '
      'rectangle and preserves manual vs calculated side', (tester)async{
    final floor=await openEntry(tester);
    final entryElement=tester.element(find.byKey(lengthKey));
    expect(field(tester,lengthKey).textInputAction,TextInputAction.next);
    expect(field(tester,angleKey).textInputAction,TextInputAction.next);

    // One numeric entry and one keyboard action, no extra button or reopen.
    await tester.enterText(find.byKey(lengthKey),'4000');
    await imeNext(tester);
    expect(floor.walls,hasLength(1));
    expect(tester.element(find.byKey(lengthKey)),same(entryElement));
    expect(field(tester,lengthKey).controller!.text,isEmpty);
    expect(field(tester,lengthKey).focusNode!.hasFocus,isTrue);
    expect(double.parse(field(tester,angleKey).controller!.text),0,
        reason:'next must not choose a turn on the user’s behalf');
    expect(find.textContaining('Стена 2 · от угла до угла'),findsOneWidget);

    final before=jsonEncode(floor.toJson());
    await tester.enterText(find.byKey(lengthKey),'0');
    await imeNext(tester);
    expect(jsonEncode(floor.toJson()),before);
    expect(find.textContaining('Введите длину от 1'),findsOneWidget);
    expect(field(tester,lengthKey).controller!.text,'0');
    expect(field(tester,lengthKey).focusNode!.hasFocus,isTrue);

    // The visible Next uses exactly the angle shown in the same sheet.
    await tester.enterText(find.byKey(lengthKey),'3000');
    await tester.enterText(find.byKey(angleKey),'90');
    await tester.tap(find.byKey(nextKey));
    await tester.pumpAndSettle();
    expect(floor.walls,hasLength(2));
    expect(field(tester,lengthKey).controller!.text,isEmpty);
    expect(field(tester,lengthKey).focusNode!.hasFocus,isTrue);
    expect(double.parse(field(tester,angleKey).controller!.text),90);
    expect(find.textContaining('Стена 3 · от угла до угла'),findsOneWidget);

    // Existing one-tap cardinal arrow and explicit inferred closure stay.
    await tester.enterText(find.byKey(lengthKey),'4000');
    await tester.tap(find.byKey(const ValueKey('side-180')));
    await tester.pumpAndSettle();
    expect(floor.walls,hasLength(3));
    expect(double.parse(field(tester,angleKey).controller!.text),180);
    await tester.tap(find.byKey(const ValueKey('close-inside-run')));
    await tester.pumpAndSettle();
    expect(find.byKey(lengthKey),findsNothing);
    expect(GeometryService.roomFaces(floor).single.areaM2,closeTo(12,.0001));
    expect(floor.dimensionRecords,hasLength(3),
        reason:'closing side is calculated, not recorded as measured');
    expect(floor.walls.every((w)=>!w.insideDraft),isTrue);
    expect(tester.takeException(),isNull);
  });

  testWidgets('six inside faces in one sheet, openings and height survive reload into estimate',
      (tester) async {
    final floor = await openEntry(tester);
    final entry = tester.element(find.byKey(lengthKey));
    for (final (length, angle) in [
      (4000, 0), (2000, 90), (1000, 180), (1000, 90), (3000, 180),
    ]) {
      await tester.enterText(find.byKey(lengthKey), length.toString());
      await tester.tap(find.byKey(ValueKey('side-$angle')));
      await tester.pumpAndSettle();
      expect(tester.element(find.byKey(lengthKey)), same(entry));
    }
    await tester.tap(find.byKey(const ValueKey('close-inside-run')));
    await tester.pumpAndSettle();
    expect(floor.dimensionRecords, hasLength(5));
    final face = GeometryService.roomFaces(floor).single;
    expect(face.edges, hasLength(6));
    expect(face.areaM2, closeTo(11, .0001));
    expect(face.perimeterM, closeTo(14, .0001));
    GeometryService.syncRoomMetadata(floor);
    floor.roomMetaByKey(face.key)!.ceilingHeightMm = 2650;
    final longest = [...floor.walls]..sort((a,b) =>
        floor.wallLengthMm(b).compareTo(floor.wallLengthMm(a)));
    longest.first.openings.add(WallOpening(id: 'd', type: OpeningType.door,
        offsetFromStartMm: 500, widthMm: 900, heightMm: 2100));
    longest[1].openings.add(WallOpening(id: 'w', type: OpeningType.window,
        offsetFromStartMm: 500, widthMm: 1200, heightMm: 1500, sillHeightMm: 800));
    final project = MeasureProject(id: 'p', name: 'Проверка', floors: [floor]);
    final saved = MeasureProject.fromJson(jsonDecode(jsonEncode(project.toJson())) as Map<String,dynamic>);
    final order = ApartmentPuttyOrder(PuttyRoom.collect(saved.floors));
    expect(order.totalM2, closeTo(14 * 2.65 - 1.89 - 1.8, .0001));
    final work = EstimateService.buildWork(saved).lines.singleWhere((l) => l.name == 'Шпаклёвка стен');
    expect(work.quantity, closeTo(order.totalM2, .0001));
    expect(tester.takeException(), isNull);
  });

  testWidgets('angle IME Next and explicit exit support arbitrary real '
      'bearings without reopening or auto-turning', (tester)async{
    final floor=await openEntry(tester);
    await tester.enterText(find.byKey(lengthKey),'1234');
    await tester.enterText(find.byKey(angleKey),'37');
    await imeNext(tester);
    expect(floor.walls,hasLength(1));
    final first=floor.walls.first;
    final a=floor.nodeById(first.startNodeId)!;
    final b=floor.nodeById(first.endNodeId)!;
    expect(GeometryService.distance(a,b),closeTo(1234,1e-8));
    expect(math.atan2(b.yMm-a.yMm,b.xMm-a.xMm)*180/math.pi,closeTo(37,1e-8));
    expect(double.parse(field(tester,angleKey).controller!.text),37);
    expect(field(tester,lengthKey).focusNode!.hasFocus,isTrue);
    expect(first.typedInsideMm,1234);

    await tester.enterText(find.byKey(lengthKey),'1000');
    await tester.enterText(find.byKey(angleKey),'127');
    await tester.tap(find.byKey(const ValueKey('wall-build-apply')));
    await tester.pumpAndSettle();
    expect(find.byKey(lengthKey),findsNothing,
        reason:'explicit build-and-return exits the sheet');
    expect(floor.walls,hasLength(2));
    final last=floor.walls.last;
    final c=floor.nodeById(last.startNodeId)!;
    final d=floor.nodeById(last.endNodeId)!;
    expect(c.id,b.id);
    expect(GeometryService.distance(c,d),closeTo(1000,1e-8));
    expect(math.atan2(d.yMm-c.yMm,d.xMm-c.xMm)*180/math.pi,closeTo(127,1e-8));
    expect(last.typedInsideMm,1000);
    expect(tester.takeException(),isNull);
  });
}


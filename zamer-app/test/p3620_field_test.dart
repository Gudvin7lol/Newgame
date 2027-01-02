import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/services/survey_geometry.dart';
import 'package:zamer_app/services/field_measure.dart';
import 'package:zamer_app/widgets/room_survey.dart';

FloorPlan room(){
  final f=FloorPlan(id:'f',name:'Обмер',nodes:[
    for(int i=0;i<4;i++)PlanNode(id:'n$i',xMm:i==1||i==2?4100:0,yMm:i>=2?3100:0),
  ],walls:[
    for(int i=0;i<4;i++)PlanWall(id:'w$i',startNodeId:'n$i',endNodeId:'n${(i+1)%4}'),
  ]);
  GeometryService.syncRoomMetadata(f);
  return f;
}

void main(){
  test('HID units are explicit and bounded',(){
    expect(readingMm('2,820\r',metres:true),2820);
    expect(readingMm('2820 мм',metres:true),2820);
    expect(readingMm('282cm'),2820);
    expect(readingMm('2.82 m'),2820);
    for(final s in ['0','NaN','-1','1,2.4','100001','2m 20']){expect(readingMm(s),isNull);}
  });
  test('recess has the same 270 degree corner in either winding',(){
    const p=[Vertex(0,0),Vertex(3,0),Vertex(3,1),Vertex(1,1),Vertex(1,3),Vertex(0,3)];
    expect(interiorDegrees(p)[3],closeTo(270,.001));
    expect(interiorDegrees(p.reversed.toList())[2],closeTo(270,.001));
  });
  test('second diagonal alone reconstructs a rectangle and conflicting pair fails',(){
    final f=room(),face=GeometryService.roomFaces(f).single;
    final lines=SurveyLine.lines(face);
    for(final l in lines)if(l!=lines[4])l.record(f,l.mm,DimensionSource.manual);
    final after=SurveyGeometry.preview(f,face);
    expect(GeometryService.roomFaces(after).single.areaM2,closeTo(12,.001));
    lines[4].record(f,lines[4].mm+50,DimensionSource.manual);
    expect(()=>SurveyGeometry.preview(f,face),throwsStateError);
  });
  test('independent level readings, interpolation, volume and persistence',(){
    final f=room(),face=GeometryService.roomFaces(f).single;
    final map=LevelMap(f,face);
    expect(map.points.length,5);
    for(int i=0;i<4;i++){
      expect(map.estimate(false,30),isNull);
      map.put(i,false,i<2?1000:1020,DimensionSource.manual);
    }
    expect(map.height(0),isNull);
    map.put(0,true,1700,DimensionSource.manual);
    final next=FloorPlan.fromJson(f.toJson());
    final restored=LevelMap(next,GeometryService.roomFaces(next).single);
    expect(restored.height(0),2700);
    expect(restored.estimate(true,0),isNull);
    final result=restored.estimate(false,30)!;
    expect(result.spread,20);
    expect(result.mean,closeTo(40,.001));
    expect(result.volume,closeTo(.48,.001));
  });
  testWidgets('one keyboard advances, return opens levels without losing measurements',(tester)async{
    final f=room(),faces=GeometryService.roomFaces(f);
    var saves=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:RoomSurvey(f,faces,()async{saves++;}))));
    await tester.tap(find.text('По порядку'));
    await tester.pumpAndSettle();
    final input=find.byKey(const ValueKey('survey-chain'));
    await tester.enterText(input,'2820');
    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(saves,1);
    expect(f.dimensionRecords[SurveyLine.lines(faces.single).first.key]?.valueMm,2820);
    expect(find.textContaining('Стена 2–3'),findsOneWidget);
    await tester.tap(find.byTooltip('К обмеру'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Высоты'));
    await tester.pumpAndSettle();
    expect(find.text('Карта высот'),findsOneWidget);
    expect(tester.takeException(),isNull);
  });
}

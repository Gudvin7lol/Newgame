import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/geometry_service.dart';
import 'package:zamer_app/widgets/elevation_electrical_editor.dart';

import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('reversed wall uses the finished left corner in both directions', (tester) async {
    const edge = FaceEdge(wallId:'w',fromNodeId:'b',toNodeId:'a');
    final face = RoomFace(key:'r',nodeIds:['b','a','c','d'],edges:const [
      edge, FaceEdge(wallId:'2',fromNodeId:'a',toNodeId:'c'),
      FaceEdge(wallId:'3',fromNodeId:'c',toNodeId:'d'),
      FaceEdge(wallId:'4',fromNodeId:'d',toNodeId:'b')],
      innerPolygon:const [math.Point<double>(3950,50),math.Point<double>(50,50),
        math.Point<double>(50,3000),math.Point<double>(3950,3000)],signedAreaMm2:12000000);
    final point = ElectricalPoint(id:'p',label:'Розетка',type:ElectricalPointType.socket,
      wallId:'w',wallSide:-1,wallOffsetMm:3200,xMm:3200,yMm:0);
    final floor = FloorPlan(id:'f',name:'F',nodes:[
      PlanNode(id:'a',xMm:0,yMm:0),PlanNode(id:'b',xMm:4000,yMm:0)],
      walls:[PlanWall(id:'w',startNodeId:'a',endNodeId:'b')],electricalPoints:[point]);
    var saves=0;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:ElevationElectricalEditor(
      floor:floor,face:face,run:const ElevationRun(id:'run',edges:[edge],lengthMm:3900,isCurved:false),
      onChanged:() async {saves++;}))));
    await tester.tap(find.textContaining('750 / 300 мм'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first,'900');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(point.wallOffsetMm,3050);
    expect(point.xMm,3050);
    expect(saves,1);
  });
  test('release gate: elevation exposes inline electrical editor', () {
    final elevation =
        File('lib/screens/layered_elevations_screen.dart').readAsStringSync();
    final editor =
        File('lib/widgets/elevation_electrical_editor.dart').readAsStringSync();

    expect(elevation.contains('ElevationElectricalEditor('), isTrue);
    expect(elevation.contains('run: sourceRun'), isTrue);
    expect(elevation.contains('onChanged: _changed'), isTrue);

    for (final required in const [
      'point.isWallDevice',
      'point.wallSide == insideSide',
      "labelText: 'От левого края развёртки'",
      "labelText: 'Высота от чистого пола'",
      'point.wallOffsetMm = offset',
      'point.heightMm = height',
      'point.xMm =',
      'point.yMm =',
      'await onChanged()',
    ]) {
      expect(
        editor.contains(required),
        isTrue,
        reason: 'Missing inline electrical edit contract: $required',
      );
    }
  });
}

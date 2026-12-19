import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/services/electrical_frame_geometry.dart';
import 'package:zamer_app/widgets/electrical_point_properties.dart';
import 'electrical_frame_fan_p15_test.dart' show fixture, frame;

void main() {
  test('P20.4 frame detects legacy wall socket without saved station', () {
    final floor = fixture();
    floor.electricalPoints.add(ElectricalPoint(id:'legacy', type:ElectricalPointType.socket,
      xMm:750,yMm:0,wallId:'w1',heightMm:300,wallSide:1));
    expect(ElectricalFrameGeometry.stationFor(floor,floor.electricalPoints.single),750);
    expect(ElectricalFrameGeometry.placementIssue(floor,frame()),contains('legacy'));
    expect(ElectricalFrameGeometry.placementIssue(floor,frame(side:-1)),isNull);
    floor.electricalPoints.single.yMm=200;
    expect(ElectricalFrameGeometry.stationFor(floor,floor.electricalPoints.single),isNull);
  });
  testWidgets('P20.4 preview retains fractional pitch and rejects conflict in editor', (tester) async {
    tester.view.physicalSize=const Size(390,844);
    tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final floor=fixture();
    final point=frame(pitch:74.5);
    floor.electricalPoints.addAll([point,ElectricalPoint(id:'legacy',
      type:ElectricalPointType.socket,xMm:750,yMm:0,wallId:'w1',heightMm:300)]);
    final before=floor.toJson();
    ElectricalPoint? saved;
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Builder(builder:(context)=>TextButton(
      onPressed:() async { saved=await showModalBottomSheet<ElectricalPoint>(context:context,
        isScrollControlled:true,builder:(_)=>ElectricalPointProperties(
          point:point,circuits:const [],floor:floor)); },
      child:const Text('Открыть'))))));
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    final pitch=find.byKey(const ValueKey('point-module-pitch'));
    await tester.ensureVisible(pitch);
    expect(tester.widget<TextField>(pitch).controller!.text,'74.5');
    final preview=find.byKey(const ValueKey('electrical-frame-preview-size'));
    await tester.ensureVisible(preview);
    expect(find.text('229 × 80 мм'),findsOneWidget);
    expect(find.byKey(const ValueKey('electrical-frame-preview-issue')),findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('point-save')));
    await tester.pumpAndSettle();
    expect(saved,isNull);
    expect(find.byKey(const ValueKey('point-save')),findsOneWidget);
    expect(floor.toJson(),before);
    expect(tester.takeException(),isNull);
  });
}

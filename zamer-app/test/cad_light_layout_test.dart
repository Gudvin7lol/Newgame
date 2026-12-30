import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/widgets/cad_dimension_layout.dart';
import 'package:zamer_app/widgets/zamer_ui_kit_v2.dart';

void main(){
  test('CAD dimensions keep screen size and avoid overlapping neighbours',(){
    for(final zoom in [.5,1.0,2.0]){
      final layout=CadDimensionLayout(zoom);
      final a=Offset.zero,b=Offset(240/zoom,0);
      final tiny=layout.place(a,Offset(8/zoom,0),80)!;
      expect(tiny.center.dy*zoom,closeTo(28,.01));
      final first=layout.place(a,b,4200)!;
      final second=layout.place(a,b,4200)!;
      expect(first.overlaps(second),isFalse);
      expect(first.overlaps(tiny),isFalse);
      expect(first.height*zoom,closeTo(17,.01));
      expect(first.center.dy*zoom,closeTo(11,.01));
    }
  });
  test('room label avoids a notch even if centroid falls inside it',(){
    final room=Path()..addPolygon(const [Offset.zero,Offset(200,0),Offset(200,60),
      Offset(60,60),Offset(60,200),Offset(0,200)],true);
    final slot=CadDimensionLayout(1).roomSlot(room,const Offset(85,85),const Size(44,20));
    expect(slot,isNotNull);
    expect(room.contains(slot!.center),isTrue);
    expect(slot.right<60 || slot.bottom<60,isTrue);
  });
  testWidgets('light dial opens and dispatches a CAD command',(tester) async {
    final commands=<String>[];
    await tester.pumpWidget(MaterialApp(home:Scaffold(body:Center(child:ZamerKitFan(
      lightCad:true,contextId:'plan.idle',
      first:const ZamerKitCommand('wall','Стена',Icons.straighten),
      second:const ZamerKitCommand('opening','Проём',Icons.door_front_door_outlined),
      outer:const [ZamerKitCommand('nodes','Узлы',Icons.edit)],
      onCommand:commands.add,
    )))));
    final arc = find.byWidgetPredicate((w) => w is CustomPaint && w.painter is CashmereFanArcPainter);
    expect(arc, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('fan-expand')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fan-item-nodes')));
    await tester.pumpAndSettle();
    expect(commands,['nodes']);
    expect(find.text('Узлы'),findsNothing);
  });
}

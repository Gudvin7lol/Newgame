import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/widgets/cad_dimension_layout.dart';
import 'package:zamer_app/widgets/zamer_ui_kit_v2.dart';

void main(){
  test('CAD dimensions keep screen size and avoid overlapping neighbours',(){
    for(final zoom in [.5,1.0,2.0]){
      final layout=CadDimensionLayout(zoom);
      final a=Offset.zero,b=Offset(240/zoom,0);
      expect(layout.place(a,Offset(48/zoom,0),1200),isNull);
      final first=layout.place(a,b,4200)!;
      final second=layout.place(a,b,4200)!;
      expect(first.overlaps(second),isFalse);
      expect(first.height*zoom,closeTo(17,.01));
      expect(first.center.dy*zoom,closeTo(11,.01));
    }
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
    await tester.tap(find.byKey(const ValueKey('fan-expand')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('fan-item-nodes')));
    await tester.pumpAndSettle();
    expect(commands,['nodes']);
    expect(find.text('Узлы'),findsNothing);
  });
}

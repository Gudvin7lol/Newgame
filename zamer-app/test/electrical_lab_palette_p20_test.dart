import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'electrical_mounting_test.dart' show mountingFixture;

void main(){
  for(final width in [360.0,390.0,430.0]){
    testWidgets('P21.1.3 all ten categories accessible via one scrolling arc at $width',(tester)async{
      tester.view.physicalSize=Size(width,800);
      tester.view.devicePixelRatio=1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final f=mountingFixture();
      final before=f.toJson();
      var saves=0;
      await tester.pumpWidget(MaterialApp(home:Scaffold(body:ElectricalScreen(
        floor:f,labCompactUi:true,requestedMode:ElectricalMode.select,
        onChanged:()async{saves++;}))));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('electrical-fan-add')));
      await tester.pumpAndSettle();
      final seen=<ElectricalPointType>{};
      List<ElectricalPointType> visible()=>ElectricalPointType.values.where((kind)=>
        find.byKey(ValueKey('electrical-add-${kind.name}')).hitTestable().evaluate().isNotEmpty).toList();
      Future<void> scroll() async {
        final first=visible().map((kind)=>find.byKey(ValueKey('electrical-add-${kind.name}')))
          .reduce((a,b)=>tester.getCenter(a).dx<tester.getCenter(b).dx?a:b);
        await tester.drag(first,const Offset(0,-54));
        await tester.pumpAndSettle();
      }
      for(var i=0;i<20;i++){
        final types=visible();
        expect(types,hasLength(5));
        seen.addAll(types);
        for(final kind in types){
          final key=find.byKey(ValueKey('electrical-add-${kind.name}'));
          expect(tester.getSize(key).height,greaterThanOrEqualTo(48));
        }
        if(seen.length==ElectricalPointType.values.length)break;
        await scroll();
      }
      expect(seen.toSet(),ElectricalPointType.values.toSet());
      for(var i=0;i<20 && !visible().contains(ElectricalPointType.junctionBox);i++){
        await scroll();
      }
      expect(visible(),contains(ElectricalPointType.junctionBox));
      await tester.tap(find.byKey(const ValueKey('electrical-add-junctionBox')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('electrical-two-ring-fan')),findsNothing);
      expect(f.toJson(),before);
      expect(saves,0);
      expect(tester.takeException(),isNull);
    });
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'electrical_mounting_test.dart' show mountingFixture;

void main(){
  for(final width in [360.0,390.0,430.0]){
    testWidgets('P20.8 all ten categories accessible without scrolling at $width',(tester)async{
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
      for(final kind in ElectricalPointType.values){
        final key=find.byKey(ValueKey('electrical-add-${kind.name}'));
        expect(key.hitTestable(),findsOneWidget);
        expect(tester.getSize(key).height,greaterThanOrEqualTo(48));
      }
      await tester.tap(find.byKey(const ValueKey('electrical-add-junctionBox')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('electrical-two-ring-fan')),findsNothing);
      expect(f.toJson(),before);
      expect(saves,0);
      expect(tester.takeException(),isNull);
    });
  }
}

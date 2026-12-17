import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/models/models.dart';
import 'package:zamer_app/main_electrical_lab.dart';
import 'package:zamer_app/services/electrical_plan_dimension.dart';
import 'package:zamer_app/services/electrical_design_engine.dart';
import 'package:zamer_app/models/electrical_design_draft.dart';
import 'package:zamer_app/screens/electrical_screen.dart';
import 'electrical_frame_fan_p15_test.dart' show fixture;
import 'electrical_lab_batch_p20_test.dart' show socket;

void main(){
 test('single-phase socket and lighting in the same room keep L1 without sorting an immutable list',(){
   final f=electricalLabFixture();
   final before=f.toJson();
   final result=ElectricalDesignEngine.calculate(f,ElectricalDesignDraft());
   expect(result.lines.any((l)=>l.kind==ElectricalConsumerKind.sockets),isTrue);
   expect(result.lines.any((l)=>l.kind==ElectricalConsumerKind.lighting),isTrue);
   expect(result.lines.every((l)=>l.phase==ElectricalPhase.l1),isTrue);
   expect(result.approvedForInstallation,isFalse);
   expect(f.toJson(),before);
 });

 test('room corner reference uses inner face and not wall axis',(){
   final f=fixture();
   final p=socket('s',800,300);
   f.electricalPoints.add(p);
   final before=f.toJson();
   final d=ElectricalPlanDimension.roomCornerPreview(f,p)!;
   expect(d.base.dx,closeTo(f.wallById('w4')!.thicknessMm/2,.01));
   expect(d.base.dy,closeTo(f.wallById('w1')!.thicknessMm/2,.01));
   expect(d.distanceMm,closeTo(800-f.wallById('w4')!.thicknessMm/2,.01));
   expect(d.finished,isFalse);
   expect(f.toJson(),before);
 });
 testWidgets('Lab loads opens with independent return to plan',(tester)async{
   tester.view.physicalSize=const Size(390,844);
   tester.view.devicePixelRatio=1;
   addTearDown(tester.view.resetPhysicalSize);
   addTearDown(tester.view.resetDevicePixelRatio);
   final f=electricalLabFixture();
   final before=f.toJson();
   await tester.pumpWidget(ElectricalLabApp(floor:f,onChanged:()async{}));
   await tester.pumpAndSettle();
   await tester.tap(find.byKey(const ValueKey('electrical-load-inventory')));
   await tester.pumpAndSettle();
   expect(find.byKey(const ValueKey('electrical-lab-back-plan')),findsOneWidget);
   expect(find.byKey(const ValueKey('electrical-loads-workspace')),findsOneWidget);
   await tester.tap(find.byKey(const ValueKey('electrical-lab-back-plan')));
   await tester.pumpAndSettle();
   expect(find.byKey(const ValueKey('electrical-fan-add')),findsOneWidget);
   expect(f.toJson(),before);
   expect(tester.takeException(),isNull);
 });
}

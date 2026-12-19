import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:zamer_app/design_system/zamer_master_theme.dart';
import 'package:zamer_app/screens/production_home_screen.dart';
import 'package:zamer_app/widgets/recovered_workspace_navigation.dart';

void main() {
  testWidgets('Cashmere Home board uses the common project shell and opens layout',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(393, 852);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: ZamerMasterTheme.dark, home: const ProductionHomeScreen()));
      await tester.pumpAndSettle();
      final board = find.text('Щит').first;
      await tester.ensureVisible(board);
      await tester.tap(board);
      await tester.pumpAndSettle();
      expect(find.byType(ZRecoveredWorkspacePrimaryNav), findsOneWidget);
      expect(find.byKey(const ValueKey('electrical-board-workspace')), findsOneWidget);
      expect(find.text('Компоновка'), findsOneWidget);
      expect(find.byKey(const ValueKey('cashmere-board-rack')), findsOneWidget);
      expect(find.byKey(const ValueKey('electrical-din-layout')), findsOneWidget);
      expect(find.text('Изменить компоновку'), findsOneWidget);
      expect(find.textContaining('Свободно '), findsWidgets);
      expect(find.byKey(const ValueKey('panel-catalog')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
}

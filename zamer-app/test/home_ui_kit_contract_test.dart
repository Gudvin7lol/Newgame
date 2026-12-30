import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:zamer_app/design_system/home_concept_assets.dart';

import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('Cashmere cover is a bundled decodable local image', () async {
    final data = await rootBundle.load(HomeConceptAssets.currentProjectCover);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
    final frame = await codec.getNextFrame();
    expect(frame.image.width, 1440);
    expect(frame.image.height, 1080);
    frame.image.dispose();
    codec.dispose();
  });
  test('production Home keeps the approved dark field composition', () {
    final source =
        File('lib/screens/production_home_screen.dart').readAsStringSync();

    for (final requiredLabel in const [
      'ЗАМЕР',
      'Обмер • проект • рабочая документация',
      'Продолжить работу',
      'ТЕКУЩИЙ ПРОЕКТ',
      'Ход ремонта',
      'Готовность объекта',
      'Финансы',
      'Документация',
      'Контроль работ',
      'Новый проект',
      'Сканировать',
      'Импорт плана',
      'Восстановить',
      'Недавние проекты',
      'Меню и настройки',
      'Замер',
      '3D',
      'Развёртки',
      'Профиль',
    ]) {
      expect(
        source.contains(requiredLabel),
        isTrue,
        reason: 'Missing approved production Home element: $requiredLabel',
      );
    }

    expect(source, isNot(contains('bottomNavigationBar:')));
    expect('FinanceScreen('.allMatches(source), hasLength(1),
        reason: 'Home must expose exactly one finance route');
    expect(source.contains('Смета и расходы'), isFalse);
    expect(source.contains("Text('Помещения',"), isFalse);
    expect(source.contains('HomeRepairSummary.fromProject(project'), isTrue);
    expect(source.contains("ValueKey('home-continue-project')"), isTrue);
    expect(source.contains('HomeConceptAssets.logo'), isTrue);
    expect(source.contains('HomeConceptAssets.currentProjectCover'), isTrue);
    expect(source.contains('const _bg = ZamerColors.background'), isTrue);
    expect(source.contains('FloorsScreen('), isFalse);
    expect(source.contains("'Оснащение'"), isFalse);
  });

  test('production build starts from the field-first Home screen', () {
    final source = File('lib/main.dart').readAsStringSync();
    expect(
      source.contains("import 'screens/production_home_screen.dart';"),
      isTrue,
    );
    expect(source.contains('home: const ProductionHomeScreen()'), isTrue);
    expect(source.contains('MasterUiPreviewScreen'), isFalse);
  });
}

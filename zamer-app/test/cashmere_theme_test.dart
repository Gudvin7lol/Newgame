import 'package:flutter_test/flutter_test.dart';
import 'package:zamer_app/design_system/zamer_tokens.dart';
import 'package:zamer_app/design_system/zamer_master_theme.dart';
import 'package:zamer_app/widgets/zamer_ui_kit_v2.dart';

void main() {
  test('Cashmere uses a single palette for the app and CAD controls', () {
    final theme = ZamerMasterTheme.dark;
    expect(ZamerColors.background.toARGB32(), 0xFF181512);
    expect(ZamerColors.accent.toARGB32(), 0xFFE3C5A2);
    expect(theme.scaffoldBackgroundColor, ZamerColors.background);
    expect(theme.colorScheme.primary, ZamerKitColors.peach);
    expect(ZamerKitColors.panel, ZamerColors.surface);
    expect(ZamerKitColors.ink, ZamerColors.accentInk);
    double contrast(double a, double b) => (a > b ? a + .05 : b + .05) / (a > b ? b + .05 : a + .05);
    expect(contrast(ZamerColors.textPrimary.computeLuminance(), ZamerColors.surface.computeLuminance()), greaterThan(4.5));
    expect(contrast(ZamerColors.accentInk.computeLuminance(), ZamerColors.accent.computeLuminance()), greaterThan(4.5));
  });
}

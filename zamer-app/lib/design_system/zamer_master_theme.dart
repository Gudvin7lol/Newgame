import 'package:flutter/cupertino.dart' show CupertinoPageTransitionsBuilder;
import 'package:flutter/material.dart';

import 'zamer_tokens.dart';

/// Shared Cashmere theme used by the full production app.
abstract final class ZamerMasterTheme {
  static Widget _press(BuildContext context, Set<WidgetState> states, Widget? child) {
    final down = states.contains(WidgetState.pressed) && !MediaQuery.disableAnimationsOf(context);
    return AnimatedScale(scale: down ? .91 : 1, curve: Curves.easeOutCubic,
      duration: Duration(milliseconds: down ? 80 : 155), child: child);
  }

  static ThemeData get dark {
    final scheme = const ColorScheme.dark(
      primary: ZamerColors.accent,
      onPrimary: ZamerColors.accentInk,
      secondary: ZamerColors.cream,
      onSecondary: ZamerColors.accentInk,
      surface: ZamerColors.surface,
      onSurface: ZamerColors.textPrimary,
      error: ZamerColors.danger,
      onError: ZamerColors.white,
      outline: ZamerColors.outline,
      outlineVariant: ZamerColors.outlineSoft,
    );

    final rounded8 = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(ZamerRadius.lg),
    );
    final rounded10 = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(ZamerRadius.lg),
    );

    return ThemeData(
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: CupertinoPageTransitionsBuilder(),
        TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
        TargetPlatform.macOS: CupertinoPageTransitionsBuilder(),
      }),
      useMaterial3: true,
      brightness: Brightness.dark,
      colorScheme: scheme,
      scaffoldBackgroundColor: ZamerColors.background,
      canvasColor: ZamerColors.background,
      dividerColor: ZamerColors.divider,
      splashFactory: InkRipple.splashFactory,
      splashColor: ZamerColors.accent.withValues(alpha: .16),
      iconButtonTheme: IconButtonThemeData(style: ButtonStyle(foregroundBuilder: _press)),
      elevatedButtonTheme: ElevatedButtonThemeData(style: ButtonStyle(foregroundBuilder: _press)),
      highlightColor: ZamerColors.accent.withValues(alpha: .035),
      focusColor: ZamerColors.accent.withValues(alpha: .10),
      fontFamilyFallback: const ['Roboto', 'Arial', 'sans-serif'],
      iconTheme: const IconThemeData(
        color: ZamerColors.textPrimary,
        size: 22,
      ),
      textTheme: const TextTheme(
        bodyLarge: ZamerTypography.body,
        bodyMedium: ZamerTypography.bodySmall,
        bodySmall: ZamerTypography.caption,
        titleLarge: ZamerTypography.h2,
        titleMedium: ZamerTypography.h4,
        titleSmall: ZamerTypography.h5,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: ZamerColors.background,
        foregroundColor: ZamerColors.textPrimary,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: ZamerColors.surfaceInput,
        isDense: true,
        hintStyle: ZamerTypography.bodySmall.copyWith(
          color: ZamerColors.textMuted,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ZamerRadius.md),
          borderSide: const BorderSide(color: ZamerColors.outline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ZamerRadius.md),
          borderSide: const BorderSide(color: ZamerColors.outline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(ZamerRadius.md),
          borderSide: const BorderSide(color: ZamerColors.accent, width: 1.4),
        ),
        prefixIconColor: ZamerColors.textSecondary,
        suffixIconColor: ZamerColors.textSecondary,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: ZamerColors.accent,
          foregroundColor: ZamerColors.accentInk,
          disabledBackgroundColor: ZamerColors.surfaceHigh,
          disabledForegroundColor: ZamerColors.textFaint,
          textStyle: ZamerTypography.button,
          shape: rounded8,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
        ).copyWith(foregroundBuilder: _press),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: ZamerColors.textPrimary,
          side: const BorderSide(color: ZamerColors.outline),
          textStyle: ZamerTypography.button,
          shape: rounded8,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        ).copyWith(foregroundBuilder: _press),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: ZamerColors.accent,
          textStyle: ZamerTypography.button,
          shape: rounded8,
        ).copyWith(foregroundBuilder: _press),
      ),
      chipTheme: ChipThemeData(
        backgroundColor: ZamerColors.surface,
        selectedColor: ZamerColors.accent,
        disabledColor: ZamerColors.surfaceLow,
        labelStyle: ZamerTypography.caption.copyWith(
          color: ZamerColors.textSecondary,
        ),
        secondaryLabelStyle: ZamerTypography.caption.copyWith(
          color: ZamerColors.accentInk,
          fontWeight: FontWeight.w700,
        ),
        side: const BorderSide(color: ZamerColors.outline),
        shape: rounded8,
        showCheckmark: false,
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? ZamerColors.white
              : ZamerColors.gray300,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? ZamerColors.accent
              : ZamerColors.surfaceHighest,
        ),
        trackOutlineColor: const WidgetStatePropertyAll(ZamerColors.outline),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: ZamerColors.accent,
        inactiveTrackColor: ZamerColors.surfaceHighest,
        thumbColor: ZamerColors.white,
        overlayColor: ZamerColors.accent.withValues(alpha: .10),
        trackHeight: 4,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: ZamerColors.surface,
        surfaceTintColor: Colors.transparent,
        shape: rounded10,
        titleTextStyle: ZamerTypography.h4,
        contentTextStyle: ZamerTypography.bodySmall,
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: ZamerColors.background,
        modalBackgroundColor: ZamerColors.background,
        surfaceTintColor: Colors.transparent,
        dragHandleColor: ZamerColors.textFaint,
        showDragHandle: true,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(ZamerRadius.xxl)),
          side: BorderSide(color: ZamerColors.outline),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ZamerColors.surfaceHighest,
        contentTextStyle: ZamerTypography.bodySmall.copyWith(
          color: ZamerColors.textPrimary,
        ),
        behavior: SnackBarBehavior.floating,
        shape: rounded10,
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
        backgroundColor: ZamerColors.accent,
        foregroundColor: ZamerColors.accentInk,
        elevation: 0,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: ZamerColors.accent,
        linearTrackColor: ZamerColors.surfaceHighest,
        circularTrackColor: ZamerColors.surfaceHighest,
      ),
    );
  }
}

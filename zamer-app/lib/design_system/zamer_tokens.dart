import 'package:flutter/material.dart';

/// Cashmere 3.0 production palette, matched to the approved dark prototype.
/// Keep engineering status colors independent of the decorative palette.
abstract final class ZamerColors {
  // Cashmere brand and surface palette.
  static const navy = Color(0xFF181512);
  static const graphite = Color(0xFF28231F);
  static const darkGray = Color(0xFF362F29);
  static const beige = Color(0xFFE3C5A2);
  static const cream = Color(0xFFF7D8B0);
  static const white = Color(0xFFFCF6ED);

  // Primary interaction accent used throughout the approved master concept.
  static const conceptAccent = Color(0xFFE3C5A2);

  // Semantic palette.
  static const success = Color(0xFF69D79B);
  static const warning = Color(0xFFFFA629);
  static const danger = Color(0xFFFF5C5C);
  static const info = Color(0xFF6EA8FF);

  // Neutral palette.
  static const gray100 = Color(0xFFFCF6ED);
  static const gray300 = Color(0xFFDED0C1);
  static const gray500 = Color(0xFFC4B9AC);
  static const gray700 = Color(0xFF887B6E);

  // Semantic aliases.
  static const accent = conceptAccent;
  static const accentInk = Color(0xFF201C14);
  static const secondary = cream;
  static const secondaryInk = Color(0xFF201C14);

  static const background = Color(0xFF181512);
  static const surfaceLow = Color(0xFF1C1916);
  static const surface = Color(0xFF28231F);
  static const surfaceInput = Color(0xFF302923);
  static const surfaceHigh = Color(0xFF362F29);
  static const surfaceHighest = Color(0xFF44392F);

  static const outline = Color(0xFF403932);
  static const outlineSoft = Color(0xFF362F29);
  static const outlineLight = Color(0xFF77695B);
  static const divider = Color(0xFF403932);
  static const focus = conceptAccent;

  static const textPrimary = white;
  static const textSecondary = Color(0xFFDED0C1);
  static const textMuted = Color(0xFFC4B9AC);
  static const textFaint = Color(0xFF9A8B7B);
}

/// Master spacing scale. The phone boards use a dense 4/8/12/16 rhythm.
abstract final class ZamerSpace {
  static const xxs = 4.0;
  static const xs = 8.0;
  static const sm = 12.0;
  static const md = 16.0;
  static const lg = 20.0;
  static const xl = 24.0;
  static const xxl = 32.0;
  static const xxxl = 40.0;
  static const jumbo = 48.0;
}

/// Master radius scale. Panels are restrained; controls are softer than the
/// old prototype but never excessively pill-shaped.
abstract final class ZamerRadius {
  static const xs = 4.0;
  static const sm = 8.0;
  static const md = 12.0;
  static const lg = 16.0;
  static const xl = 20.0;
  static const xxl = 24.0;
  static const pill = 999.0;
}

/// Base component dimensions derived from the approved phone frames.
abstract final class ZamerSize {
  static const referenceWidth = 390.0;
  static const referenceHeight = 844.0;
  static const contentWidth = 358.0;

  static const topBar = 56.0;
  static const minTouch = 44.0;
  static const button = 52.0;
  static const input = 48.0;
  static const bottomNavigation = 72.0;
  static const cardSmall = 80.0;
  static const cardMedium = 120.0;

  static const iconSm = 18.0;
  static const iconMd = 24.0;
  static const iconLg = 28.0;
}

/// Typography tuned to the master concept's compact phone layouts.
abstract final class ZamerTypography {
  static const h1 = TextStyle(
    color: ZamerColors.textPrimary,
    fontSize: 28,
    height: 34 / 28,
    fontWeight: FontWeight.w700,
  );

  static const h2 = TextStyle(
    color: ZamerColors.textPrimary,
    fontSize: 22,
    height: 28 / 22,
    fontWeight: FontWeight.w700,
  );

  static const h3 = TextStyle(
    color: ZamerColors.textPrimary,
    fontSize: 18,
    height: 24 / 18,
    fontWeight: FontWeight.w700,
  );

  static const h4 = TextStyle(
    color: ZamerColors.textPrimary,
    fontSize: 16,
    height: 22 / 16,
    fontWeight: FontWeight.w600,
  );

  static const h5 = TextStyle(
    color: ZamerColors.textPrimary,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
  );

  static const body = TextStyle(
    color: ZamerColors.textPrimary,
    fontSize: 15,
    height: 21 / 15,
    fontWeight: FontWeight.w400,
  );

  static const bodySmall = TextStyle(
    color: ZamerColors.textSecondary,
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w400,
  );

  static const caption = TextStyle(
    color: ZamerColors.textMuted,
    fontSize: 11,
    height: 15 / 11,
    fontWeight: FontWeight.w400,
  );

  static const button = TextStyle(
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w600,
  );

  static const technical = TextStyle(
    color: ZamerColors.textPrimary,
    fontSize: 13,
    height: 18 / 13,
    fontWeight: FontWeight.w500,
  );

  static const measurement = TextStyle(
    color: ZamerColors.textPrimary,
    fontSize: 14,
    height: 20 / 14,
    fontWeight: FontWeight.w600,
  );

  static const pageTitle = h1;
  static const sectionTitle = h3;
  static const sheetTitle = h3;
}

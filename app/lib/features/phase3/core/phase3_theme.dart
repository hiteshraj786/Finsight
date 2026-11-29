import 'package:flutter/material.dart';

/// Semantic tonal variants used across Phase 3 cards, chips, and banners.
///
/// Colors are always paired with an icon and text label so status is never
/// conveyed by color alone.
enum Phase3SemanticTone {
  /// Safe to buy, money coming in, matched, or funded.
  positive,

  /// Low headroom, needs review, or upcoming attention required.
  caution,

  /// Blocked purchase, shortfall, overdue due, or debt you owe.
  negative,

  /// Brand accent, informational callout, or active selection.
  brand,

  /// Ordinary outflows, recurring bills, and neutral metadata.
  neutral,
}

/// Design tokens and semantic palette for Phase 3 UI surfaces.
@immutable
class Phase3ThemeExtension extends ThemeExtension<Phase3ThemeExtension> {
  /// Gradient hero top-left stop. Calibrated for >= 4.5:1 white text contrast.
  final Color heroGradientStart;

  /// Gradient hero bottom-right stop.
  final Color heroGradientEnd;

  /// Primary text rendered over the purple hero gradient.
  final Color heroPrimaryText;

  /// Secondary text rendered over the purple hero gradient (>= 92% white).
  final Color heroSecondaryText;

  /// Translucent pill fill rendered inside gradient hero cards.
  final Color heroChipBackground;

  /// Translucent pill border inside gradient hero cards.
  final Color heroChipBorder;

  /// Card surface fill.
  final Color surfaceCard;

  /// Muted inset card / input surface fill.
  final Color surfaceMuted;

  /// Subtle hairline border for cards and dividers.
  final Color borderSubtle;

  /// Sticky bottom bar fill.
  final Color stickyBarBackground;

  /// Primary body text color.
  final Color textPrimary;

  /// Secondary metadata text color (>= 4.5:1 against card surfaces).
  final Color textSecondary;

  final Color positiveBg;
  final Color positiveFg;
  final Color cautionBg;
  final Color cautionFg;
  final Color negativeBg;
  final Color negativeFg;
  final Color brandBg;
  final Color brandFg;
  final Color neutralBg;
  final Color neutralFg;

  /// Horizontal screen margin (`20dp`).
  final double pagePadding;

  /// Top gap between AppBar and first hero / content card (`12dp`).
  final double heroTopGap;

  /// Vertical rhythm between sections (`16dp`).
  final double sectionGap;

  /// Bottom extra scroll clearance above sticky action bar (`24dp`).
  final double stickyScrollClearance;

  /// Card corner radius (`18dp`).
  final double cardRadius;

  /// Minimum interactive tap target dimension (`48dp`).
  final double minTouchTarget;

  const Phase3ThemeExtension({
    required this.heroGradientStart,
    required this.heroGradientEnd,
    required this.heroPrimaryText,
    required this.heroSecondaryText,
    required this.heroChipBackground,
    required this.heroChipBorder,
    required this.surfaceCard,
    required this.surfaceMuted,
    required this.borderSubtle,
    required this.stickyBarBackground,
    required this.textPrimary,
    required this.textSecondary,
    required this.positiveBg,
    required this.positiveFg,
    required this.cautionBg,
    required this.cautionFg,
    required this.negativeBg,
    required this.negativeFg,
    required this.brandBg,
    required this.brandFg,
    required this.neutralBg,
    required this.neutralFg,
    this.pagePadding = 20.0,
    this.heroTopGap = 12.0,
    this.sectionGap = 16.0,
    this.stickyScrollClearance = 24.0,
    this.cardRadius = 18.0,
    this.minTouchTarget = 48.0,
  });

  /// Light mode Phase 3 palette.
  static const light = Phase3ThemeExtension(
    heroGradientStart: Color(0xFF702CE8),
    heroGradientEnd: Color(0xFF5E1FD6),
    heroPrimaryText: Color(0xFFFFFFFF),
    heroSecondaryText: Color(0xEBFFFFFF),
    heroChipBackground: Color(0x2EFFFFFF),
    heroChipBorder: Color(0x52FFFFFF),
    surfaceCard: Color(0xFFFFFFFF),
    surfaceMuted: Color(0xFFF6F6FA),
    borderSubtle: Color(0xFFE6E7EE),
    stickyBarBackground: Color(0xFFFFFFFF),
    textPrimary: Color(0xFF1D1F24),
    textSecondary: Color(0xFF5A5D6C),
    positiveBg: Color(0xFFE6F7F0),
    positiveFg: Color(0xFF006E45),
    cautionBg: Color(0xFFFEF3C7),
    cautionFg: Color(0xFF92400E),
    negativeBg: Color(0xFFFFECEF),
    negativeFg: Color(0xFFC81E2B),
    brandBg: Color(0xFFEEE5FF),
    brandFg: Color(0xFF5E1FD6),
    neutralBg: Color(0xFFF1F2F6),
    neutralFg: Color(0xFF3B4048),
  );

  /// Dark mode Phase 3 palette.
  static const dark = Phase3ThemeExtension(
    heroGradientStart: Color(0xFF6622DE),
    heroGradientEnd: Color(0xFF4B16B5),
    heroPrimaryText: Color(0xFFFFFFFF),
    heroSecondaryText: Color(0xEBFFFFFF),
    heroChipBackground: Color(0x2EFFFFFF),
    heroChipBorder: Color(0x52FFFFFF),
    surfaceCard: Color(0xFF1F1B29),
    surfaceMuted: Color(0xFF282334),
    borderSubtle: Color(0xFF373147),
    stickyBarBackground: Color(0xFF1B1724),
    textPrimary: Color(0xFFF4F3F8),
    textSecondary: Color(0xFFB8B6C7),
    positiveBg: Color(0xFF132E24),
    positiveFg: Color(0xFF6EE7B7),
    cautionBg: Color(0xFF33250B),
    cautionFg: Color(0xFFFCD34D),
    negativeBg: Color(0xFF3B1519),
    negativeFg: Color(0xFFFCA5A5),
    brandBg: Color(0xFF2E1E52),
    brandFg: Color(0xFFD8B4FE),
    neutralBg: Color(0xFF282436),
    neutralFg: Color(0xFFD4D6DC),
  );

  /// Resolves background color for [tone].
  Color toneBackground(Phase3SemanticTone tone) {
    return switch (tone) {
      Phase3SemanticTone.positive => positiveBg,
      Phase3SemanticTone.caution => cautionBg,
      Phase3SemanticTone.negative => negativeBg,
      Phase3SemanticTone.brand => brandBg,
      Phase3SemanticTone.neutral => neutralBg,
    };
  }

  /// Resolves foreground text/icon color for [tone].
  Color toneForeground(Phase3SemanticTone tone) {
    return switch (tone) {
      Phase3SemanticTone.positive => positiveFg,
      Phase3SemanticTone.caution => cautionFg,
      Phase3SemanticTone.negative => negativeFg,
      Phase3SemanticTone.brand => brandFg,
      Phase3SemanticTone.neutral => neutralFg,
    };
  }

  /// Resolves a crisp border color for [tone] surfaces/chips.
  Color toneBorder(Phase3SemanticTone tone) {
    return switch (tone) {
      Phase3SemanticTone.neutral => borderSubtle,
      _ => toneForeground(tone).withValues(alpha: 0.28),
    };
  }

  @override
  Phase3ThemeExtension copyWith({
    Color? heroGradientStart,
    Color? heroGradientEnd,
    Color? heroPrimaryText,
    Color? heroSecondaryText,
    Color? heroChipBackground,
    Color? heroChipBorder,
    Color? surfaceCard,
    Color? surfaceMuted,
    Color? borderSubtle,
    Color? stickyBarBackground,
    Color? textPrimary,
    Color? textSecondary,
    Color? positiveBg,
    Color? positiveFg,
    Color? cautionBg,
    Color? cautionFg,
    Color? negativeBg,
    Color? negativeFg,
    Color? brandBg,
    Color? brandFg,
    Color? neutralBg,
    Color? neutralFg,
    double? pagePadding,
    double? heroTopGap,
    double? sectionGap,
    double? stickyScrollClearance,
    double? cardRadius,
    double? minTouchTarget,
  }) {
    return Phase3ThemeExtension(
      heroGradientStart: heroGradientStart ?? this.heroGradientStart,
      heroGradientEnd: heroGradientEnd ?? this.heroGradientEnd,
      heroPrimaryText: heroPrimaryText ?? this.heroPrimaryText,
      heroSecondaryText: heroSecondaryText ?? this.heroSecondaryText,
      heroChipBackground: heroChipBackground ?? this.heroChipBackground,
      heroChipBorder: heroChipBorder ?? this.heroChipBorder,
      surfaceCard: surfaceCard ?? this.surfaceCard,
      surfaceMuted: surfaceMuted ?? this.surfaceMuted,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      stickyBarBackground: stickyBarBackground ?? this.stickyBarBackground,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      positiveBg: positiveBg ?? this.positiveBg,
      positiveFg: positiveFg ?? this.positiveFg,
      cautionBg: cautionBg ?? this.cautionBg,
      cautionFg: cautionFg ?? this.cautionFg,
      negativeBg: negativeBg ?? this.negativeBg,
      negativeFg: negativeFg ?? this.negativeFg,
      brandBg: brandBg ?? this.brandBg,
      brandFg: brandFg ?? this.brandFg,
      neutralBg: neutralBg ?? this.neutralBg,
      neutralFg: neutralFg ?? this.neutralFg,
      pagePadding: pagePadding ?? this.pagePadding,
      heroTopGap: heroTopGap ?? this.heroTopGap,
      sectionGap: sectionGap ?? this.sectionGap,
      stickyScrollClearance:
          stickyScrollClearance ?? this.stickyScrollClearance,
      cardRadius: cardRadius ?? this.cardRadius,
      minTouchTarget: minTouchTarget ?? this.minTouchTarget,
    );
  }

  @override
  Phase3ThemeExtension lerp(
    covariant ThemeExtension<Phase3ThemeExtension>? other,
    double t,
  ) {
    if (other is! Phase3ThemeExtension) return this;
    return Phase3ThemeExtension(
      heroGradientStart:
          Color.lerp(heroGradientStart, other.heroGradientStart, t)!,
      heroGradientEnd: Color.lerp(heroGradientEnd, other.heroGradientEnd, t)!,
      heroPrimaryText: Color.lerp(heroPrimaryText, other.heroPrimaryText, t)!,
      heroSecondaryText:
          Color.lerp(heroSecondaryText, other.heroSecondaryText, t)!,
      heroChipBackground:
          Color.lerp(heroChipBackground, other.heroChipBackground, t)!,
      heroChipBorder: Color.lerp(heroChipBorder, other.heroChipBorder, t)!,
      surfaceCard: Color.lerp(surfaceCard, other.surfaceCard, t)!,
      surfaceMuted: Color.lerp(surfaceMuted, other.surfaceMuted, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      stickyBarBackground:
          Color.lerp(stickyBarBackground, other.stickyBarBackground, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      positiveBg: Color.lerp(positiveBg, other.positiveBg, t)!,
      positiveFg: Color.lerp(positiveFg, other.positiveFg, t)!,
      cautionBg: Color.lerp(cautionBg, other.cautionBg, t)!,
      cautionFg: Color.lerp(cautionFg, other.cautionFg, t)!,
      negativeBg: Color.lerp(negativeBg, other.negativeBg, t)!,
      negativeFg: Color.lerp(negativeFg, other.negativeFg, t)!,
      brandBg: Color.lerp(brandBg, other.brandBg, t)!,
      brandFg: Color.lerp(brandFg, other.brandFg, t)!,
      neutralBg: Color.lerp(neutralBg, other.neutralBg, t)!,
      neutralFg: Color.lerp(neutralFg, other.neutralFg, t)!,
    );
  }
}

/// Convenient accessor for [Phase3ThemeExtension] on [BuildContext].
extension Phase3ThemeContext on BuildContext {
  Phase3ThemeExtension get p3 {
    final theme = Theme.of(this);
    final ext = theme.extension<Phase3ThemeExtension>();
    if (ext != null) return ext;
    return theme.brightness == Brightness.dark
        ? Phase3ThemeExtension.dark
        : Phase3ThemeExtension.light;
  }
}

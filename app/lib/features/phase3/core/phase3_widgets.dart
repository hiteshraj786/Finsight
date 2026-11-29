import 'package:flutter/material.dart';

import 'phase3_formatters.dart';
import 'phase3_strings.dart';
import 'phase3_theme.dart';

/// Unified AppBar for all Phase 3 screens (GB-3).
///
/// Enforces: 56dp height, centered title, 48x48dp back button when applicable,
/// at most one trailing action (also >= 48x48dp), and zero elevation/shadow
/// over hero cards (GB-2).
class Phase3AppBar extends StatelessWidget implements PreferredSizeWidget {
  final String title;
  final VoidCallback? onBack;
  final bool showBackButton;
  final Widget? trailingAction;

  const Phase3AppBar({
    super.key,
    required this.title,
    this.onBack,
    this.showBackButton = true,
    this.trailingAction,
  });

  @override
  Size get preferredSize => const Size.fromHeight(56);

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final theme = Theme.of(context);
    final canPop = showBackButton && (onBack != null || Navigator.canPop(context));

    return AppBar(
      toolbarHeight: 56,
      centerTitle: true,
      elevation: 0,
      scrolledUnderElevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      backgroundColor: theme.scaffoldBackgroundColor,
      foregroundColor: p3.textPrimary,
      automaticallyImplyLeading: false,
      leadingWidth: canPop ? 56 : 0,
      leading: canPop
          ? Padding(
              padding: const EdgeInsets.only(left: 4),
              child: IconButton(
                tooltip: Phase3Strings.backTooltip,
                constraints: BoxConstraints.tightFor(
                  width: p3.minTouchTarget,
                  height: p3.minTouchTarget,
                ),
                onPressed: onBack ?? () => Navigator.of(context).maybePop(),
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  size: 20,
                  color: p3.textPrimary,
                ),
              ),
            )
          : null,
      title: Text(
        title,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.titleMedium?.copyWith(
          color: p3.textPrimary,
          fontWeight: FontWeight.w700,
          fontSize: 18,
        ),
      ),
      actions: trailingAction == null
          ? null
          : <Widget>[
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    minWidth: p3.minTouchTarget,
                    minHeight: p3.minTouchTarget,
                  ),
                  child: Center(child: trailingAction!),
                ),
              ),
            ],
    );
  }
}

/// Safe-area-aware bottom container with subtle top border and 20dp outer
/// padding so CTAs never sit flush against screen edges (CA-1).
class StickyBottomBar extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;

  const StickyBottomBar({
    super.key,
    required this.child,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    return Material(
      color: p3.stickyBarBackground,
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: p3.borderSubtle),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: padding ??
                EdgeInsets.fromLTRB(p3.pagePadding, 12, p3.pagePadding, 16),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Page scaffold that keeps [stickyBar] outside the scrollable viewport so
/// bottom CTAs can never overlap the last scrollable item (GB-1), while
/// maintaining 20dp horizontal padding and a 12dp gap below the AppBar (GB-2).
class StickyBottomScaffold extends StatelessWidget {
  final PreferredSizeWidget appBar;
  final Widget body;
  final Widget? stickyBar;
  final Widget? offlineBanner;
  final Widget? staleBanner;
  final bool wrapInScrollView;
  final ScrollController? scrollController;
  final EdgeInsetsGeometry? scrollPadding;

  const StickyBottomScaffold({
    super.key,
    required this.appBar,
    required this.body,
    this.stickyBar,
    this.offlineBanner,
    this.staleBanner,
    this.wrapInScrollView = true,
    this.scrollController,
    this.scrollPadding,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final effectivePadding = scrollPadding ??
        EdgeInsets.fromLTRB(
          p3.pagePadding,
          p3.heroTopGap,
          p3.pagePadding,
          p3.stickyScrollClearance,
        );

    final Widget mainContent = wrapInScrollView
        ? SingleChildScrollView(
            controller: scrollController,
            padding: effectivePadding,
            child: body,
          )
        : body;

    return Scaffold(
      appBar: appBar,
      body: Column(
        children: <Widget>[
          ?offlineBanner,
          ?staleBanner,
          Expanded(child: mainContent),
          if (stickyBar != null) StickyBottomBar(child: stickyBar!),
        ],
      ),
    );
  }
}

/// Primary purple gradient hero card with contrast-safe text defaults (GB-5).
class Phase3HeroCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const Phase3HeroCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(20),
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[p3.heroGradientStart, p3.heroGradientEnd],
        ),
        borderRadius: BorderRadius.circular(p3.cardRadius),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: p3.heroPrimaryText),
        child: Padding(
          padding: padding,
          child: child,
        ),
      ),
    );
  }
}

/// Standard white/dark surface card with subtle border.
class Phase3SurfaceCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Phase3SemanticTone? accentTone;

  const Phase3SurfaceCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.accentTone,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final borderColor = accentTone != null
        ? p3.toneBorder(accentTone!)
        : p3.borderSubtle;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: p3.surfaceCard,
        borderRadius: BorderRadius.circular(p3.cardRadius),
        border: Border.all(color: borderColor),
      ),
      child: Padding(
        padding: padding,
        child: child,
      ),
    );
  }
}

/// Read-only semantic pill badge always pairing an [icon] with [label] (GB-7).
class Phase3StatusChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final Phase3SemanticTone tone;
  final bool onHero;

  const Phase3StatusChip({
    super.key,
    required this.label,
    required this.icon,
    this.tone = Phase3SemanticTone.neutral,
    this.onHero = false,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final bg = onHero ? p3.heroChipBackground : p3.toneBackground(tone);
    final fg = onHero ? p3.heroPrimaryText : p3.toneForeground(tone);
    final border = onHero ? p3.heroChipBorder : p3.toneBorder(tone);

    return Semantics(
      readOnly: true,
      label: label,
      child: ExcludeSemantics(
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(icon, size: 15, color: fg),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      height: 1.25,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Interactive action pill button guaranteed to meet 48x48dp hit targets (GB-6).
class Phase3ActionChipButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final Phase3SemanticTone tone;
  final bool onHero;
  final String? semanticsLabel;

  const Phase3ActionChipButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.tone = Phase3SemanticTone.brand,
    this.onHero = false,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final bg = onHero ? p3.heroChipBackground : p3.toneBackground(tone);
    final fg = onHero ? p3.heroPrimaryText : p3.toneForeground(tone);
    final border = onHero ? p3.heroChipBorder : p3.toneBorder(tone);

    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: semanticsLabel ?? label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: p3.minTouchTarget,
              minHeight: p3.minTouchTarget,
            ),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: border),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        if (icon != null) ...<Widget>[
                          Icon(icon, size: 16, color: fg),
                          const SizedBox(width: 6),
                        ],
                        Flexible(
                          child: Text(
                            label,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fg,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Labeled progress bar with mandatory left/right captions and semantics (GB-11).
class LabeledProgressBar extends StatelessWidget {
  final double progress;
  final String leftLabel;
  final String rightLabel;
  final Phase3SemanticTone tone;
  final bool onHero;
  final String? semanticsLabel;

  const LabeledProgressBar({
    super.key,
    required this.progress,
    required this.leftLabel,
    required this.rightLabel,
    this.tone = Phase3SemanticTone.brand,
    this.onHero = false,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final clamped = progress.isNaN ? 0.0 : progress.clamp(0.0, 1.0);
    final pct = (clamped * 100).round();
    final trackColor = onHero
        ? p3.heroPrimaryText.withValues(alpha: 0.24)
        : p3.neutralBg;
    final fillColor = onHero ? p3.heroPrimaryText : p3.toneForeground(tone);
    final labelColor = onHero ? p3.heroSecondaryText : p3.textSecondary;

    return Semantics(
      label: semanticsLabel ?? '$leftLabel, $rightLabel',
      value: '$pct%',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  leftLabel,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: labelColor,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  rightLabel,
                  textAlign: TextAlign.end,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: MoneyFormatter.tabular(
                    TextStyle(
                      color: labelColor,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 8,
              child: LinearProgressIndicator(
                value: clamped,
                backgroundColor: trackColor,
                valueColor: AlwaysStoppedAnimation<Color>(fillColor),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Full-row tappable item with >= 48dp touch height, wrapping copy (GB-4), and
/// optional non-gesture overflow menu action (GB-10).
class SettingRow extends StatelessWidget {
  final String title;
  final String? subtitle;
  final String? trailingText;
  final IconData? leadingIcon;
  final Phase3SemanticTone leadingTone;
  final VoidCallback? onTap;
  final List<PopupMenuEntry<String>>? overflowItems;
  final ValueChanged<String>? onOverflowSelected;
  final bool showChevron;

  const SettingRow({
    super.key,
    required this.title,
    this.subtitle,
    this.trailingText,
    this.leadingIcon,
    this.leadingTone = Phase3SemanticTone.brand,
    this.onTap,
    this.overflowItems,
    this.onOverflowSelected,
    this.showChevron = true,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: p3.minTouchTarget),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: <Widget>[
              if (leadingIcon != null) ...<Widget>[
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: p3.toneBackground(leadingTone),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    leadingIcon,
                    size: 20,
                    color: p3.toneForeground(leadingTone),
                  ),
                ),
                const SizedBox(width: 12),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: p3.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p3.textSecondary,
                          fontSize: 13,
                          height: 1.35,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              if (trailingText != null && trailingText!.isNotEmpty) ...<Widget>[
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 112),
                  child: Text(
                    trailingText!,
                    textAlign: TextAlign.end,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: MoneyFormatter.tabular(
                      TextStyle(
                        color: p3.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ],
              if (overflowItems != null && overflowItems!.isNotEmpty)
                PopupMenuButton<String>(
                  tooltip: Phase3Strings.moreActionsTooltip,
                  constraints: BoxConstraints(
                    minWidth: p3.minTouchTarget,
                    minHeight: p3.minTouchTarget,
                  ),
                  onSelected: onOverflowSelected,
                  itemBuilder: (_) => overflowItems!,
                  icon: Icon(Icons.more_vert_rounded, color: p3.textSecondary),
                )
              else if (onTap != null && showChevron) ...<Widget>[
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: p3.textSecondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Uniform single-choice radio selection row (GB-10).
class Phase3RadioRow<T> extends StatelessWidget {
  final T value;
  final T? groupValue;
  final ValueChanged<T?>? onChanged;
  final String title;
  final String? subtitle;
  final String? trailingText;

  const Phase3RadioRow({
    super.key,
    required this.value,
    required this.groupValue,
    required this.onChanged,
    required this.title,
    this.subtitle,
    this.trailingText,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    final selected = value == groupValue;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      selected: selected,
      child: Material(
        color: selected ? p3.brandBg.withValues(alpha: 0.45) : p3.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          onTap: onChanged == null ? null : () => onChanged!(value),
          borderRadius: BorderRadius.circular(14),
          child: Container(
            constraints: BoxConstraints(minHeight: p3.minTouchTarget + 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: selected ? p3.brandFg : p3.borderSubtle,
                width: selected ? 1.5 : 1,
              ),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(
              children: <Widget>[
                Icon(
                  selected
                      ? Icons.radio_button_checked_rounded
                      : Icons.radio_button_off_rounded,
                  color: selected ? p3.brandFg : p3.textSecondary,
                  size: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  flex: 3,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p3.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: p3.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailingText != null && trailingText!.isNotEmpty) ...<Widget>[
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 2,
                    child: Text(
                      trailingText!,
                      textAlign: TextAlign.end,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: MoneyFormatter.tabular(
                        TextStyle(
                          color: p3.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Shared skeleton loading placeholder (GB-12).
class Phase3LoadingSkeleton extends StatelessWidget {
  final int cardCount;

  const Phase3LoadingSkeleton({
    super.key,
    this.cardCount = 3,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          height: 136,
          decoration: BoxDecoration(
            color: p3.surfaceMuted,
            borderRadius: BorderRadius.circular(p3.cardRadius),
          ),
        ),
        SizedBox(height: p3.sectionGap),
        for (var i = 0; i < cardCount; i++) ...<Widget>[
          Container(
            height: 76,
            decoration: BoxDecoration(
              color: p3.surfaceMuted,
              borderRadius: BorderRadius.circular(p3.cardRadius),
              border: Border.all(color: p3.borderSubtle),
            ),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Container(
                  width: 150,
                  height: 12,
                  decoration: BoxDecoration(
                    color: p3.borderSubtle,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  width: 220,
                  height: 10,
                  decoration: BoxDecoration(
                    color: p3.borderSubtle,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
              ],
            ),
          ),
          if (i < cardCount - 1) const SizedBox(height: 12),
        ],
      ],
    );
  }
}

/// Shared empty state card with optional primary CTA (GB-12).
class Phase3EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const Phase3EmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    return Phase3SurfaceCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: p3.brandBg,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 26, color: p3.brandFg),
          ),
          const SizedBox(height: 14),
          Text(
            title,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p3.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p3.textSecondary,
              fontSize: 14,
              height: 1.4,
            ),
          ),
          if (actionLabel != null && onAction != null) ...<Widget>[
            const SizedBox(height: 16),
            FilledButton(
              onPressed: onAction,
              style: FilledButton.styleFrom(
                minimumSize: Size(140, p3.minTouchTarget),
              ),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// Shared recoverable error card with >= 48dp Retry CTA (GB-12).
class Phase3ErrorState extends StatelessWidget {
  final String? title;
  final String? message;
  final VoidCallback? onRetry;

  const Phase3ErrorState({
    super.key,
    this.title,
    this.message,
    this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    return Phase3SurfaceCard(
      accentTone: Phase3SemanticTone.negative,
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(
            Icons.error_outline_rounded,
            size: 32,
            color: p3.negativeFg,
          ),
          const SizedBox(height: 10),
          Text(
            title ?? Phase3Strings.defaultErrorTitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p3.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            message ?? Phase3Strings.defaultErrorMessage,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p3.textSecondary,
              fontSize: 14,
              height: 1.4,
            ),
          ),
          if (onRetry != null) ...<Widget>[
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh_rounded, size: 18),
              label: Text(Phase3Strings.retry),
              style: OutlinedButton.styleFrom(
                minimumSize: Size(128, p3.minTouchTarget),
                foregroundColor: p3.negativeFg,
                side: BorderSide(color: p3.toneBorder(Phase3SemanticTone.negative)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Non-intrusive offline connectivity banner (GB-12).
class Phase3OfflineBanner extends StatelessWidget {
  final String? title;
  final String? subtitle;

  const Phase3OfflineBanner({
    super.key,
    this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    return Material(
      color: p3.cautionBg,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: p3.toneBorder(Phase3SemanticTone.caution)),
          ),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: p3.pagePadding,
          vertical: 10,
        ),
        child: Row(
          children: <Widget>[
            Icon(Icons.cloud_off_rounded, size: 18, color: p3.cautionFg),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                subtitle ?? title ?? Phase3Strings.offlineSubtitle,
                style: TextStyle(
                  color: p3.cautionFg,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Banner indicating stale balance or sync timestamps with a Refresh action (GB-12).
class Phase3StaleBanner extends StatelessWidget {
  final String asOfLabel;
  final VoidCallback? onRefresh;

  const Phase3StaleBanner({
    super.key,
    required this.asOfLabel,
    this.onRefresh,
  });

  @override
  Widget build(BuildContext context) {
    final p3 = context.p3;
    return Material(
      color: p3.neutralBg,
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: p3.borderSubtle)),
        ),
        padding: EdgeInsets.fromLTRB(p3.pagePadding, 6, 12, 6),
        child: Row(
          children: <Widget>[
            Icon(Icons.schedule_rounded, size: 16, color: p3.textSecondary),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                Phase3Strings.staleAsOf(asOfLabel),
                style: TextStyle(
                  color: p3.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            if (onRefresh != null)
              TextButton(
                onPressed: onRefresh,
                style: TextButton.styleFrom(
                  minimumSize: Size(p3.minTouchTarget, p3.minTouchTarget),
                  foregroundColor: p3.brandFg,
                ),
                child: Text(Phase3Strings.refresh),
              ),
          ],
        ),
      ),
    );
  }
}

/// Shared unsaved-changes confirmation dialog triggered on Back when dirty (GB-14).
Future<bool> showDiscardChangesDialog(BuildContext context) async {
  final p3 = context.p3;
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogContext) {
      return AlertDialog(
        title: Text(Phase3Strings.discardTitle),
        content: Text(Phase3Strings.discardMessage),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            style: TextButton.styleFrom(
              minimumSize: Size(64, p3.minTouchTarget),
            ),
            child: Text(Phase3Strings.keepEditing),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              minimumSize: Size(64, p3.minTouchTarget),
              backgroundColor: p3.negativeFg,
              foregroundColor: Colors.white,
            ),
            child: Text(Phase3Strings.discard),
          ),
        ],
      );
    },
  );
  return result ?? false;
}

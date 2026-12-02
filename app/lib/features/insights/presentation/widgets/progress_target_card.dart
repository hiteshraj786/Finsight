import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// One card design for every "amount against a target" in Insights:
/// category budgets, savings goals and wishlist items.
class ProgressTargetCard extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;

  /// Short label next to the title, e.g. "Goal", "Wishlist", "Over".
  final String? badge;
  final Color? badgeColor;

  /// e.g. "₹2,400 of ₹5,000".
  final String amountLine;

  /// 0..1+; values above 1 fill the bar in [overColor].
  final double progress;
  final String? footnote;
  final VoidCallback? onTap;
  final Widget? trailing;

  const ProgressTargetCard({
    super.key,
    required this.icon,
    required this.color,
    required this.title,
    required this.amountLine,
    required this.progress,
    this.badge,
    this.badgeColor,
    this.footnote,
    this.onTap,
    this.trailing,
  });

  static const overColor = Color(0xFFFD3C4A);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final over = progress > 1;
    final barColor = over ? overColor : color;
    return Material(
      color: scheme.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: scheme.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(icon, color: color, size: 20),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                            if (badge != null) ...[
                              const SizedBox(width: 8),
                              _Badge(
                                text: badge!,
                                color: badgeColor ?? scheme.primary,
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          amountLine,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress.clamp(0, 1).toDouble(),
                  minHeight: 8,
                  backgroundColor: scheme.surfaceContainerHighest,
                  valueColor: AlwaysStoppedAnimation(barColor),
                ),
              ),
              if (footnote != null) ...[
                const SizedBox(height: 8),
                Text(
                  footnote!,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: over ? overColor : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  final String text;
  final Color color;
  const _Badge({required this.text, required this.color});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      style: GoogleFonts.inter(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        color: color,
      ),
    ),
  );
}

/// A thin budget bar for a category row: spent against its monthly budget.
class InlineBudgetBar extends StatelessWidget {
  final int spentPaise;
  final int limitPaise;
  final Color color;

  const InlineBudgetBar({
    super.key,
    required this.spentPaise,
    required this.limitPaise,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ratio = limitPaise <= 0 ? 0.0 : spentPaise / limitPaise;
    return ClipRRect(
      borderRadius: BorderRadius.circular(4),
      child: LinearProgressIndicator(
        value: ratio.clamp(0, 1).toDouble(),
        minHeight: 5,
        backgroundColor: scheme.surfaceContainerHighest,
        valueColor: AlwaysStoppedAnimation(
          ratio > 1 ? ProgressTargetCard.overColor : color,
        ),
      ),
    );
  }
}

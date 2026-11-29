import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

enum StatusChipKind { onTrack, nearLimit, overBudget, custom }

class StatusChip extends StatelessWidget {
  final String label;
  final StatusChipKind kind;
  final Color? customBackground;
  final Color? customTextColor;
  final IconData? icon;

  const StatusChip({
    super.key,
    required this.label,
    this.kind = StatusChipKind.onTrack,
    this.customBackground,
    this.customTextColor,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    Color bg;
    Color fg;

    switch (kind) {
      case StatusChipKind.onTrack:
        bg = isDark ? const Color(0xFF143127) : const Color(0xFFE6F7F0);
        fg = isDark ? const Color(0xFF34D399) : const Color(0xFF00A86B);
        break;
      case StatusChipKind.nearLimit:
        bg = isDark ? const Color(0xFF332612) : const Color(0xFFFFF7E6);
        fg = isDark ? const Color(0xFFFBBF24) : const Color(0xFFE69100);
        break;
      case StatusChipKind.overBudget:
        bg = isDark ? const Color(0xFF381A20) : const Color(0xFFFFECEF);
        fg = isDark ? const Color(0xFFFF6B76) : const Color(0xFFFD3C4A);
        break;
      case StatusChipKind.custom:
        bg = customBackground ?? scheme.surfaceContainerHighest;
        fg = customTextColor ?? scheme.primary;
        break;
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// How far back an SMS import reads the inbox.
enum ImportPeriod {
  oneMonth('Last 1 month', 1),
  threeMonths('Last 3 months', 3),
  sixMonths('Last 6 months', 6),
  oneYear('Last 1 year', 12),
  allTime('All time', null);

  final String label;
  final int? months;
  const ImportPeriod(this.label, this.months);

  /// Earliest SMS date to import, or null to import the whole inbox.
  DateTime? since(DateTime now) => months == null
      ? null
      : DateTime(now.year, now.month - months!, now.day);
}

/// Asks which period to import. Returns null if the user cancels.
class ImportPeriodSheet extends StatelessWidget {
  const ImportPeriodSheet({super.key});

  static Future<ImportPeriod?> show(BuildContext context) {
    return showModalBottomSheet<ImportPeriod>(
      context: context,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: SmsColors.of(context).surface,
      builder: (_) => const ImportPeriodSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = SmsColors.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text(
              'Import SMS from',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: s.textPrimary,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'Only bank SMS from accounts you have added are imported.',
              style: TextStyle(
                fontFamily: 'Inter',
                fontSize: 13,
                color: s.textSecondary,
              ),
            ),
          ),
          for (final period in ImportPeriod.values)
            ListTile(
              leading: Icon(
                period == ImportPeriod.allTime
                    ? Icons.all_inclusive_rounded
                    : Icons.date_range_rounded,
                color: s.primary,
              ),
              title: Text(
                period.label,
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontWeight: FontWeight.w600,
                  color: s.textPrimary,
                ),
              ),
              onTap: () => Navigator.pop(context, period),
            ),
        ],
      ),
    );
  }
}

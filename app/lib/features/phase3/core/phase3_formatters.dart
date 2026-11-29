import 'package:flutter/widgets.dart';

import 'phase3_strings.dart';

/// Signature for an injectable clock used to derive relative dates cleanly.
typedef Clock = DateTime Function();

/// Indian-locale money formatter backed strictly by integer [paise].
///
/// Enforces:
/// - Indian digit grouping (`₹1,20,000`)
/// - True Unicode minus sign `U+2212` (`−₹2,100`) instead of ASCII hyphen
/// - Explicit `+` prefix when [showPlus] is true (`+₹1,650`)
/// - Whole-rupee decimal omission (`120000` -> `₹1,200`) and 2 decimals when
///   fractional paise exist (`120050` -> `₹1,200.50`)
/// - Tabular figure [TextStyle] helper to prevent jitter during updates
abstract final class MoneyFormatter {
  static const String _rupeeSymbol = '₹';
  static const String minusSign = '\u2212';

  /// Formats [paise] using `en_IN` grouping rules.
  static String format(
    int paise, {
    bool showPlus = false,
  }) {
    if (paise == 0) {
      return '${_rupeeSymbol}0';
    }

    final isNegative = paise < 0;
    final absPaise = BigInt.from(paise).abs();
    final wholeRupees = absPaise ~/ BigInt.from(100);
    final remPaise = (absPaise % BigInt.from(100)).toInt();

    final groupedRupees = _groupIndianDigits(wholeRupees.toString());
    final fraction = remPaise == 0
        ? ''
        : '.${remPaise.toString().padLeft(2, '0')}';

    final prefix = isNegative
        ? minusSign
        : (showPlus ? '+' : '');

    return '$prefix$_rupeeSymbol$groupedRupees$fraction';
  }

  /// Convenience formatter for dedup counted shares (GB-9), avoiding `-₹600`
  /// wording that looks like a cash deduction.
  static String countedShare(int paise) {
    return '${Phase3Strings.t('Counted')}: ${format(paise.abs())}';
  }

  /// Applies `FontFeature.tabularFigures()` to [style] so currency columns align.
  static TextStyle tabular(TextStyle style) {
    final existing = style.fontFeatures ?? const <FontFeature>[];
    if (existing.contains(const FontFeature.tabularFigures())) {
      return style;
    }
    return style.copyWith(
      fontFeatures: <FontFeature>[
        ...existing,
        const FontFeature.tabularFigures(),
      ],
    );
  }

  static String _groupIndianDigits(String digits) {
    if (digits.length <= 3) return digits;
    final lastThree = digits.substring(digits.length - 3);
    var prefix = digits.substring(0, digits.length - 3);
    final groups = <String>[];
    while (prefix.length > 2) {
      groups.add(prefix.substring(prefix.length - 2));
      prefix = prefix.substring(0, prefix.length - 2);
    }
    if (prefix.isNotEmpty) {
      groups.add(prefix);
    }
    return '${groups.reversed.join(',')},$lastThree';
  }
}

/// Derives relative and absolute date strings from an injected [Clock].
class RelativeDateFormatter {
  static const List<String> _shortMonths = <String>[
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];

  static const List<String> _fullMonths = <String>[
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  final Clock clock;

  const RelativeDateFormatter({this.clock = DateTime.now});

  /// Formats a due date relative to the current calendar day from [clock].
  String formatDue(DateTime dueDate) {
    final delta = _calendarDayDiff(clock(), dueDate);
    if (delta == 0) return Phase3Strings.dueToday;
    if (delta == 1) return Phase3Strings.dueTomorrow;
    if (delta > 1) return Phase3Strings.inDays(delta);
    return Phase3Strings.daysOverdue(-delta);
  }

  /// Formats any date (past or future) relative to today.
  String formatRelativeDay(DateTime date) {
    final delta = _calendarDayDiff(clock(), date);
    if (delta == 0) return Phase3Strings.today;
    if (delta == 1) return Phase3Strings.tomorrow;
    if (delta == -1) return Phase3Strings.yesterday;
    if (delta > 1) return Phase3Strings.inDays(delta);
    return Phase3Strings.daysAgo(-delta);
  }

  /// Formats an absolute date string such as `20 Nov` or `20 Nov 2026`.
  String formatAbsolute(DateTime date, {bool includeYear = false}) {
    final local = date.toLocal();
    final base = '${local.day} ${_shortMonths[local.month - 1]}';
    return includeYear ? '$base ${local.year}' : base;
  }

  /// Combines relative text with full spoken absolute date for accessibility.
  String formatDueSemantics(DateTime dueDate) {
    final local = dueDate.toLocal();
    final full = '${local.day} ${_fullMonths[local.month - 1]} ${local.year}';
    return '${formatDue(dueDate)}, $full';
  }

  /// Formats short month+year header such as `Nov 2026`.
  String formatMonthYear(DateTime date) {
    final local = date.toLocal();
    return '${_shortMonths[local.month - 1]} ${local.year}';
  }

  static int _calendarDayDiff(DateTime from, DateTime to) {
    final a = from.toLocal();
    final b = to.toLocal();
    final aDay = DateTime.utc(a.year, a.month, a.day);
    final bDay = DateTime.utc(b.year, b.month, b.day);
    return bDay.difference(aDay).inDays;
  }
}

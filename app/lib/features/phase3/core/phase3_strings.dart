import '../../../core/services/language_service.dart';

/// Centralized user-facing Phase 3 glossary and UI strings.
///
/// Every string passes through [LanguageService.translate] so future
/// translations can be added without modifying widget code.
abstract final class Phase3Strings {
  static String t(String key) => LanguageService.translate(key);

  // Unified Glossary (GB-8)
  static String get savingsReserve => t('Savings reserve');
  static String get safeHeadroom => t('Safe headroom');
  static String get leftAfterPurchase => t('Left after purchase');
  static String get upcomingBillsAndEmis => t('Upcoming bills & EMIs');
  static String get splitwiseDuesYouOwe => t('Splitwise dues you owe');
  static String get verdictSafe => t('YES - SAFE');
  static String get verdictCaution => t('CAUTION');
  static String get verdictBlocked => t('NO - BLOCKED');
  static String get matchedTab => t('Matched');
  static String get autoMatched => t('Auto-matched');
  static String get needsReview => t('Needs review');
  static String get manuallyLinked => t('Manually linked');
  static String get breakdown => t('Breakdown');
  static String get settleUp => t('Settle up');
  static String get notYetTab => t('Not yet');
  static String get exportAction => t('Export');
  static String get restoreAction => t('Restore');

  // Shared Navigation / Chrome
  static String get backTooltip => t('Go back');
  static String get moreActionsTooltip => t('More actions');

  // Relative Dates (GB-13)
  static String get today => t('Today');
  static String get tomorrow => t('Tomorrow');
  static String get yesterday => t('Yesterday');
  static String get dueToday => t('Due today');
  static String get dueTomorrow => t('Due tomorrow');
  static String inDays(int days) => '${t('In')} $days ${days == 1 ? t('day') : t('days')}';
  static String daysAgo(int days) => '$days ${days == 1 ? t('day') : t('days')} ${t('ago')}';
  static String daysOverdue(int days) => '$days ${days == 1 ? t('day') : t('days')} ${t('overdue')}';

  // Shared Async / Empty / Error / Banner States (GB-12)
  static String get offlineTitle => t('You are offline');
  static String get offlineSubtitle =>
      t('Showing saved local data. Sync actions will resume when online.');
  static String staleAsOf(String timeLabel) =>
      '${t('Data as of')} $timeLabel';
  static String get refresh => t('Refresh');
  static String get retry => t('Retry');
  static String get defaultErrorTitle => t('Something went wrong');
  static String get defaultErrorMessage =>
      t('Unable to load latest details right now.');

  // Discard Changes Dialog (GB-14)
  static String get discardTitle => t('Discard unsaved changes?');
  static String get discardMessage =>
      t('Your edits have not been saved yet.');
  static String get keepEditing => t('Keep editing');
  static String get discard => t('Discard');
}

import '../rules/category_rules.dart';
import '../rules/merchant_directory.dart';

class SmsCategorizer {
  const SmsCategorizer();

  /// Whether [keyword] appears in [lowerParty] at the start of a word, so
  /// "ola" matches "Ola" and "Olacabs" but not "Dola Ram" or "Gola Fresh".
  /// Keywords shorter than 4 letters ("vi", "ola") must be a whole word.
  static bool keywordMatches(String lowerParty, String keyword) {
    if (keyword.isEmpty) return false;
    return (_keywordPatterns[keyword] ??= RegExp(
      '(?<![a-z0-9])${RegExp.escape(keyword)}'
      '${keyword.length < 4 ? r'(?![a-z0-9])' : ''}',
    )).hasMatch(lowerParty);
  }

  static final _keywordPatterns = <String, RegExp>{};

  String categorize(String party) {
    final known = MerchantDirectory.match(party);
    if (known != null) return known.category;

    final lowerParty = party.toLowerCase();
    String bestCategory = 'Uncategorized';
    int bestLength = 0;

    for (final entry in categoryRules.entries) {
      final category = entry.key;
      final keywords = entry.value;
      for (final keyword in keywords) {
        final kwLower = keyword.toLowerCase();
        if (keywordMatches(lowerParty, kwLower)) {
          if (kwLower.length > bestLength) {
            bestLength = kwLower.length;
            bestCategory = category;
          }
        }
      }
    }
    return bestCategory;
  }
}

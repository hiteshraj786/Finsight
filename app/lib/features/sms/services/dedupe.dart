import '../models/parsed_transaction.dart';

class TransactionDeduplicator {
  static const timestampWindow = Duration(minutes: 10);
  final Set<String> _seenReferences = {};
  final Map<String, List<ParsedTransaction>> _seenBuckets = {};

  void reset() {
    _seenReferences.clear();
    _seenBuckets.clear();
  }

  bool isDuplicate(ParsedTransaction tx) {
    // 1. Same reference (when present)
    if (tx.reference != null && tx.reference!.trim().isNotEmpty) {
      final ref = tx.reference!.trim().toLowerCase();
      if (_seenReferences.contains(ref)) {
        return true;
      }
    }

    // 2. Same amount/type/account/party within a short delivery window (O(1) bucketed).
    final bucketKey = '${tx.amountPaise}:${tx.type.name}';
    final bucket = _seenBuckets[bucketKey];
    if (bucket != null) {
      final account = (tx.accountLast4 ?? '').trim();
      final party = tx.party.trim().toLowerCase();
      final duplicate = bucket.any(
        (other) =>
            (other.accountLast4 ?? '').trim() == account &&
            other.party.trim().toLowerCase() == party &&
            other.date.difference(tx.date).abs() <= timestampWindow,
      );
      if (duplicate) {
        return true;
      }
    }

    // Record as seen
    if (tx.reference != null && tx.reference!.trim().isNotEmpty) {
      _seenReferences.add(tx.reference!.trim().toLowerCase());
    }
    (_seenBuckets[bucketKey] ??= []).add(tx);

    return false;
  }
}

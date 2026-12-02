import '../data/transaction_repository.dart';
import '../models/parsed_transaction.dart';
import '../models/payment_method.dart';

/// Limits SMS transactions to the bank accounts the user has added.
///
/// The last 4 digits of every added account are saved in the local database
/// so the background SMS handler, which has no login session, can read them.
class AccountScope {
  AccountScope._();

  static const stateKey = 'registeredAccountLast4';

  /// Last 4 digits of each masked account number, e.g. "XXXX1234" -> "1234".
  static Set<String> last4Of(Iterable<String> maskedNumbers) => {
    for (final masked in maskedNumbers)
      if (masked.replaceAll(RegExp(r'\D'), '') case final d when d.length >= 4)
        d.substring(d.length - 4),
  };

  /// Whether [tx] belongs to one of the [registered] accounts.
  ///
  /// With no accounts added yet every transaction is kept, so the app is not
  /// empty before setup. SMS that name no account (some UPI and wallet
  /// messages) cannot be attributed, so they are kept too. Card payments
  /// name the card number, not the account, and card SMS only go to the
  /// cardholder, so they are kept as well.
  static bool allows(ParsedTransaction tx, Set<String> registered) {
    final last4 = tx.accountLast4?.trim() ?? '';
    return registered.isEmpty ||
        last4.isEmpty ||
        tx.paymentMethod == PaymentMethod.card ||
        registered.contains(last4);
  }

  static Future<Set<String>> load(TransactionRepository repository) async {
    final raw = await repository.getAppState(stateKey);
    if (raw == null || raw.isEmpty) return {};
    return raw.split(',').where((d) => d.isNotEmpty).toSet();
  }

  static Future<void> save(
    TransactionRepository repository,
    Set<String> registered,
  ) =>
      repository.setAppState(stateKey, (registered.toList()..sort()).join(','));
}

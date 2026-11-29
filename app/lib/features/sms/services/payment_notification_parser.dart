import '../models/parsed_transaction.dart';
import '../models/payment_method.dart';
import '../models/payment_notification_event.dart';
import '../models/raw_sms_message.dart';
import '../models/transaction_type.dart';
import 'payment_method_detector.dart';
import 'sms_categorizer.dart';
import 'sms_filter.dart';
import 'sms_parser.dart';

class NotificationParseOutcome {
  final ParsedTransaction? transaction;
  final String reason;

  const NotificationParseOutcome({this.transaction, required this.reason});
}

class PaymentNotificationParser {
  static const int maxBodyLength = 4096;

  final SmsParser _smsParser;
  final SmsCategorizer _categorizer;
  final PaymentMethodDetector _methodDetector;

  const PaymentNotificationParser({
    SmsParser smsParser = const SmsParser(),
    SmsCategorizer categorizer = const SmsCategorizer(),
    PaymentMethodDetector methodDetector = const PaymentMethodDetector(),
  }) : _smsParser = smsParser,
       _categorizer = categorizer,
       _methodDetector = methodDetector;

  static const List<String> _hardRejectedPhrases = [
    'requested',
    'has requested',
    'wants to',
    'collect request',
    'payment request',
    'processing',
    'split request',
    'reminder',
    'otp',
    'one time password',
    'verification code',
    'do not share',
    'failed',
    'declined',
    'unsuccessful',
    'pre-approved',
    'loan',
    'emi offer',
    'bill due',
    'is due',
    'due on',
    'pay now',
    'pending',
    'expired',
    'cancelled',
    'canceled',
  ];

  static const List<String> _promoRejectedPhrases = [
    'scratch card',
    'reward',
    'cashback',
    'refer',
    'offer',
    'win',
    'earn',
    'click',
  ];

  static const List<String> _completedActionWords = [
    'paid',
    'sent',
    'received',
    'debited',
    'credited',
    'spent',
    'withdrawn',
    'deposited',
    'transferred',
    'refund',
    'refunded',
    'payment successful',
    'transaction successful',
    'money sent',
    'money received',
  ];

  static const List<String> _strongTransactionVerbs = [
    'paid',
    'debited',
    'credited',
    'sent',
    'received',
    'transferred',
    'withdrawn',
    'spent',
    'refunded',
  ];

  static const Set<String> _upiAppNames = {
    'google pay',
    'google pay business',
    'google wallet',
    'phonepe',
    'phonepe business',
    'paytm',
    'paytm business',
    'bhim',
    'bhim sbi pay',
    'cred',
    'amazon pay',
    'mobikwik',
    'freecharge',
  };

  static const Set<String> _genericTitles = {
    'google pay',
    'google pay business',
    'google wallet',
    'gpay',
    'phonepe',
    'phonepe business',
    'paytm',
    'paytm business',
    'bhim',
    'bhim sbi pay',
    'amazon pay',
    'cred',
    'mobikwik',
    'freecharge',
    'payment successful',
    'payment complete',
    'money sent',
    'money received',
    'payment alert',
    'transaction alert',
    'transaction successful',
    'upi payment',
    'debit alert',
    'credit alert',
    'hdfc bank',
    'icici bank',
    'icici imobile',
    'sbi yono',
    'yono lite sbi',
    'sbi',
    'axis bank',
    'axis mobile',
    'kotak bank',
  };

  static final RegExp _paymentSuccessfulRegex = RegExp(
    r'\b(?:payment|transaction|txn|transfer|upi\s+payment)\b.{0,80}?\b(?:successful|succeeded|completed|complete|done)\b',
    caseSensitive: false,
  );

  static final RegExp _startsWithPromoRegex = RegExp(
    r'^(?:scratch card|reward|cashback|win\b|earn\b|refer\b|offer\b)',
    caseSensitive: false,
  );

  static final RegExp _paidYouRegex = RegExp(
    r'^(.+?)\s+(?:has\s+)?(?:paid|sent)\s+you\b',
    caseSensitive: false,
  );

  static final RegExp _startsWithPaidYouRegex = RegExp(
    r'^(?:has\s+)?(?:paid|sent)\s+you\b',
    caseSensitive: false,
  );

  static final RegExp _youPaidPartyRegex = RegExp(
    r"^(?:you\s+)?(?:paid|sent)\s+(?!to\b|you\b|rs\.?\b|inr\b|₹)([A-Za-z][A-Za-z0-9\s.&'\-]{1,39}?)\s+(?:₹|Rs\.?|INR)\s*[\d,]+",
    caseSensitive: false,
  );

  static final RegExp _creditRegex = RegExp(
    r'\b(?:received|credited|deposited|refunded|refund|money\s+received|paid\s+you|sent\s+you)\b',
    caseSensitive: false,
  );

  static final RegExp _debitRegex = RegExp(
    r'\b(?:paid|sent|debited|spent|withdrawn|transferred|money\s+sent)\b',
    caseSensitive: false,
  );

  static final RegExp _trailingNoiseRegex = RegExp(
    r'\s*(?:(?:is|was|has\s+been)\s+)?\b(?:successful|succeeded|completed|complete|done|tap\s+to\s+view(?:\s+details)?|tap\s+to\s+see|view\s+details)\b.*$',
    caseSensitive: false,
  );

  ParsedTransaction? parse(PaymentNotificationEvent event) =>
      parseWithReason(event).transaction;

  NotificationParseOutcome parseWithReason(PaymentNotificationEvent event) {
    final combined = event.combinedBody.trim();
    if (combined.isEmpty) {
      return const NotificationParseOutcome(reason: 'empty');
    }

    final bounded = combined.length > maxBodyLength
        ? combined.substring(0, maxBodyLength)
        : combined;
    final lower = bounded.toLowerCase();

    for (final phrase in _hardRejectedPhrases) {
      if (_matchesPhrase(lower, phrase)) {
        return const NotificationParseOutcome(reason: 'rejected_phrase');
      }
    }

    if (!SmsFilter.amountRegex.hasMatch(bounded)) {
      return const NotificationParseOutcome(reason: 'no_amount');
    }

    final hasPaymentSuccess = _paymentSuccessfulRegex.hasMatch(bounded);
    var hasAction = hasPaymentSuccess;
    if (!hasAction) {
      for (final word in _completedActionWords) {
        if (_matchesPhrase(lower, word)) {
          hasAction = true;
          break;
        }
      }
    }
    if (!hasAction) {
      return const NotificationParseOutcome(reason: 'no_action_word');
    }

    final hasPromoPhrase = _promoRejectedPhrases.any(
      (phrase) => _matchesPhrase(lower, phrase),
    );
    if (hasPromoPhrase) {
      final hasStrongVerb = _strongTransactionVerbs.any(
        (verb) => _matchesPhrase(lower, verb),
      );
      final allowWithFooter =
          (hasStrongVerb || hasPaymentSuccess) &&
          !_startsWithPromoRegex.hasMatch(lower.trim());
      if (!allowWithFooter) {
        return const NotificationParseOutcome(reason: 'promo');
      }
    }

    // Detect "Rahul Sharma paid you ₹500", "Amit" + "Paid you ₹300",
    // "You paid Saurabh Kumar ₹1.00", or "Payment of ₹X to Y successful".
    TransactionType? explicitType;
    String? explicitParty;

    final boundedText = event.text.length > maxBodyLength
        ? event.text.substring(0, maxBodyLength)
        : event.text;
    final paidYouTextMatch = _paidYouRegex.firstMatch(boundedText.trim());
    if (paidYouTextMatch != null) {
      explicitType = TransactionType.credit;
      explicitParty = _cleanCandidate(paidYouTextMatch.group(1));
    } else if (_startsWithPaidYouRegex.hasMatch(boundedText.trim())) {
      explicitType = TransactionType.credit;
      explicitParty = _cleanTitleAsParty(event.title);
    } else {
      final paidYouCombined = _paidYouRegex.firstMatch(bounded);
      if (paidYouCombined != null) {
        explicitType = TransactionType.credit;
        explicitParty = _cleanCandidate(paidYouCombined.group(1));
      } else {
        final youPaidMatch =
            _youPaidPartyRegex.firstMatch(boundedText.trim()) ??
            _youPaidPartyRegex.firstMatch(bounded);
        if (youPaidMatch != null) {
          explicitType = TransactionType.debit;
          explicitParty = _cleanCandidate(youPaidMatch.group(1));
        } else if (hasPaymentSuccess && !_creditRegex.hasMatch(lower)) {
          explicitType = TransactionType.debit;
        }
      }
    }

    var baseParsed = _smsParser.parse(
      RawSmsMessage(
        sender: 'NOTIF:${event.appName}',
        body: bounded,
        date: event.timestamp,
      ),
      isLowConfidence: false,
    );

    if (baseParsed == null && explicitType != null) {
      final prefix = explicitType == TransactionType.credit
          ? 'Received '
          : 'Paid ';
      baseParsed = _smsParser.parse(
        RawSmsMessage(
          sender: 'NOTIF:${event.appName}',
          body: '$prefix$bounded',
          date: event.timestamp,
        ),
        isLowConfidence: false,
      );
    }

    if (baseParsed == null) {
      return const NotificationParseOutcome(reason: 'sms_parser_null');
    }

    final TransactionType resolvedType;
    if (explicitType != null) {
      resolvedType = explicitType;
    } else {
      final creditMatch = _creditRegex.firstMatch(lower);
      final debitMatch = _debitRegex.firstMatch(lower);
      if (creditMatch != null &&
          (debitMatch == null || creditMatch.start <= debitMatch.start)) {
        resolvedType = TransactionType.credit;
      } else {
        resolvedType = baseParsed.type;
      }
    }

    final sanitizedExplicit = _stripTrailingNoise(explicitParty ?? '');
    final sanitizedBase = _stripTrailingNoise(baseParsed.party);

    var resolvedParty =
        (sanitizedExplicit.isNotEmpty && _isValidMerchant(sanitizedExplicit))
        ? sanitizedExplicit
        : (sanitizedBase.isNotEmpty && _isValidMerchant(sanitizedBase)
              ? sanitizedBase
              : baseParsed.party);
    if (resolvedParty == 'Unknown' ||
        resolvedParty.trim().isEmpty ||
        !_isValidMerchant(resolvedParty)) {
      final fromTitle = _cleanTitleAsParty(event.title);
      resolvedParty = fromTitle ?? 'Unknown';
    }

    var method = _methodDetector.detect(bounded);
    if (method == PaymentMethod.unknown &&
        _upiAppNames.contains(event.appName.toLowerCase())) {
      method = PaymentMethod.upi;
    }

    final category = _categorizer.categorize(resolvedParty);

    final tx = baseParsed.copyWith(
      type: resolvedType,
      party: resolvedParty,
      category: category,
      lowConfidence: false,
      confidenceReason: null,
      sender: 'NOTIF:${event.appName}',
      paymentMethod: method,
    );
    return NotificationParseOutcome(
      transaction: tx,
      reason: 'parsed:${resolvedType.name}',
    );
  }

  String _stripTrailingNoise(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final stripped = trimmed.replaceAll(_trailingNoiseRegex, '').trim();
    return _cleanCandidate(stripped);
  }

  String? _cleanTitleAsParty(String title) {
    final trimmed = title.trim();
    if (trimmed.isEmpty) return null;
    if (_genericTitles.contains(trimmed.toLowerCase())) return null;
    final cleaned = _cleanCandidate(trimmed);
    return _isValidMerchant(cleaned) ? cleaned : null;
  }

  String _cleanCandidate(String? raw) {
    if (raw == null) return '';
    var text = raw.trim();
    text = text.replaceAll(RegExp(r'^[^\w]+|[^\w]+$'), '').trim();
    text = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (text.isEmpty) return '';
    return text
        .split(' ')
        .map((w) {
          if (w.isEmpty) return w;
          if (w.length == 1) return w.toUpperCase();
          return w[0].toUpperCase() + w.substring(1).toLowerCase();
        })
        .join(' ');
  }

  bool _isValidMerchant(String candidate) {
    if (candidate.isEmpty || candidate.length > 40) return false;
    if (_genericTitles.contains(candidate.toLowerCase())) return false;
    if (RegExp(r'^\d+$').hasMatch(candidate)) return false;
    if (SmsFilter.amountRegex.hasMatch(candidate)) return false;
    if (RegExp(
      r'^(?:you|someone|payment|money|upi|bank|successful|completed)$',
      caseSensitive: false,
    ).hasMatch(candidate)) {
      return false;
    }
    return true;
  }

  bool _matchesPhrase(String lowerText, String phrase) {
    if (RegExp(r'^\w+$').hasMatch(phrase)) {
      return RegExp(
        r'\b' + RegExp.escape(phrase) + r'\b',
        caseSensitive: false,
      ).hasMatch(lowerText);
    }
    return lowerText.contains(phrase);
  }
}

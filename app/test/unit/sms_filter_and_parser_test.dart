import 'package:flutter_test/flutter_test.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/payment_method.dart';
import 'package:finsight/features/sms/models/raw_sms_message.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:finsight/features/sms/services/dedupe.dart';
import 'package:finsight/features/sms/services/payment_method_detector.dart';
import 'package:finsight/features/sms/services/sms_filter.dart';
import 'package:finsight/features/sms/services/sms_parser.dart';
import 'package:finsight/features/sms/services/sms_pipeline.dart';

void main() {
  final date = DateTime(2026, 11, 20, 14, 30);

  group('SmsFilter', () {
    const filter = SmsFilter();

    test('rejects OTP, promo, reminder, and failed messages', () {
      expect(
        filter
            .evaluate('Your OTP is 492011 for Rs.500 txn. Do not share.')
            .rejectionReason,
        RejectionReason.otp,
      );
      expect(
        filter
            .evaluate('Pre-approved loan offer of Rs.500000! Click http://bit.ly')
            .rejectionReason,
        RejectionReason.promo,
      );
      expect(
        filter
            .evaluate('Your electricity bill of Rs.1250 is due on 25 Nov.')
            .rejectionReason,
        RejectionReason.reminder,
      );
      expect(
        filter
            .evaluate('Payment of Rs.350 at Amazon failed due to timeout.')
            .rejectionReason,
        RejectionReason.failedTransaction,
      );
      expect(
        filter
            .evaluate('Rs.350 debited transaction was reversed.')
            .rejectionReason,
        RejectionReason.failedTransaction,
      );
    });

    test('accepts reversed refund credit and completed bank debits', () {
      final refund = filter.evaluate(
        'Rs.499.00 refunded and reversed to A/c XX1234.',
        sender: 'VM-HDFCBK',
      );
      expect(refund.isAccepted, isTrue);

      final debit = filter.evaluate(
        'INR 1,250.50 debited from A/c **4321 at Swiggy.',
        sender: 'AD-ICICIB',
      );
      expect(debit.isAccepted, isTrue);
      expect(debit.isLowConfidence, isFalse);
    });

    test('marks empty or numeric senders as low confidence', () {
      expect(filter.isSenderLowConfidence(null), isTrue);
      expect(filter.isSenderLowConfidence(''), isTrue);
      expect(filter.isSenderLowConfidence('+919876543210'), isTrue);
      expect(filter.isSenderLowConfidence('VM-SBIINB'), isFalse);
    });

    test('rejects empty body and body without amount or action word', () {
      expect(filter.evaluate('').rejectionReason, RejectionReason.noAmount);
      expect(
        filter.evaluate('Paid successfully to merchant').rejectionReason,
        RejectionReason.noAmount,
      );
      expect(
        filter.evaluate('Your balance is Rs.5000').rejectionReason,
        RejectionReason.noActionWord,
      );
    });
  });

  group('SmsParser', () {
    const parser = SmsParser();

    test('parses debit, credit, UPI slash, VPA, account last4, and reference', () {
      final upiDebit = parser.parse(
        RawSmsMessage(
          sender: 'JX-HDFCBK',
          body:
              'Amt Sent Rs.1,499.5 from HDFC Bank A/c ending 9876 To Zomato Ref No 432198765432',
          date: date,
        ),
      );
      expect(upiDebit, isNotNull);
      expect(upiDebit!.amountPaise, 149950);
      expect(upiDebit.type, TransactionType.debit);
      expect(upiDebit.party, 'Zomato');
      expect(upiDebit.category, 'Food');
      expect(upiDebit.accountLast4, '9876');
      expect(upiDebit.reference, '432198765432');
      expect(upiDebit.paymentMethod, PaymentMethod.upi);

      final credit = parser.parse(
        RawSmsMessage(
          sender: 'VK-SBIINB',
          body: 'Your A/c XX1122 is credited by Rs.25,000.00 from Acme Corp Ltd Ref 998877',
          date: date,
        ),
      );
      expect(credit, isNotNull);
      expect(credit!.type, TransactionType.credit);
      expect(credit.amountPaise, 2500000);
      expect(credit.accountLast4, '1122');
      expect(credit.reference, '998877');
    });

    test('rejects zero-amount, negative/malformed decimals, and extreme amounts', () {
      expect(
        parser.parse(
          RawSmsMessage(
            sender: 'HDFCBK',
            body: 'Rs.0.00 debited from A/c XX1234 at Cafe',
            date: date,
          ),
        ),
        isNull,
      );
      expect(
        parser.parse(
          RawSmsMessage(
            sender: 'HDFCBK',
            body: 'Rs.99999999999999999999.00 debited at Test',
            date: date,
          ),
        ),
        isNull,
      );
    });

    test('handles unicode, special characters, and oversized SMS safely', () {
      final unicodeTx = parser.parse(
        RawSmsMessage(
          sender: 'AX-AXISBK',
          body: '₹420.75 paid to Chai ☕ Point via UPI Ref 112233445566',
          date: date,
        ),
      );
      expect(unicodeTx, isNotNull);
      expect(unicodeTx!.amountPaise, 42075);

      final hugeBody =
          'Rs.199.00 debited via UPI to Uber ${'extra noise ' * 2000}Ref 123456789012';
      final hugeTx = parser.parse(
        RawSmsMessage(sender: 'HDFCBK', body: hugeBody, date: date),
      );
      expect(hugeTx, isNotNull);
      expect(hugeTx!.amountPaise, 19900);
    });
  });

  group('PaymentMethodDetector', () {
    const detector = PaymentMethodDetector();

    test('classifies UPI, ATM, NetBanking, Card, and Unknown', () {
      expect(detector.detect('Paid to alice@okaxis'), PaymentMethod.upi);
      expect(
        detector.detect('Cash withdrawal at ATM Mumbai'),
        PaymentMethod.atm,
      );
      expect(
        detector.detect('NEFT transfer of Rs.5000 completed'),
        PaymentMethod.netBanking,
      );
      expect(
        detector.detect('Spent Rs.800 on Credit Card ending 4455'),
        PaymentMethod.card,
      );
      expect(
        detector.detect('Rs.100 debited from account'),
        PaymentMethod.unknown,
      );
    });
  });

  group('TransactionDeduplicator & SmsPipeline', () {
    test('deduplicates by reference and resets cleanly', () {
      final dedupe = TransactionDeduplicator();
      final a = ParsedTransaction(
        amountPaise: 50000,
        type: TransactionType.debit,
        party: 'Swiggy',
        category: 'Food',
        reference: 'REF123',
        date: date,
      );
      final b = a.copyWith(date: date.add(const Duration(hours: 2)));
      expect(dedupe.isDuplicate(a), isFalse);
      expect(dedupe.isDuplicate(b), isTrue);
      dedupe.reset();
      expect(dedupe.isDuplicate(b), isFalse);
    });

    test('pipeline summarizes checked, accepted, duplicate, and rejected counts', () {
      final result = SmsPipeline().processMessages([
        RawSmsMessage(
          sender: 'VM-HDFCBK',
          body: 'Rs.250 debited via UPI to Swiggy Ref No 111122223333',
          date: date,
        ),
        RawSmsMessage(
          sender: 'VM-HDFCBK',
          body: 'Rs.250 debited via UPI to Swiggy Ref No 111122223333',
          date: date.add(const Duration(seconds: 10)),
        ),
        RawSmsMessage(
          sender: 'VM-HDFCBK',
          body: 'Your OTP is 889900. Do not share.',
          date: date,
        ),
        RawSmsMessage(
          sender: 'VM-HDFCBK',
          body: 'Your bill of Rs.900 is due on 30 Nov.',
          date: date,
        ),
      ]);
      expect(result.messagesChecked, 4);
      expect(result.transactionsFound, 1);
      expect(result.duplicates, 1);
      expect(result.skipped, 2);
      expect(result.unreadableMessages, hasLength(1));
    });
  });
}

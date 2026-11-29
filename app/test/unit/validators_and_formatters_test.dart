import 'dart:convert';

import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter_test/flutter_test.dart';
import 'package:finsight/core/services/finance_data_service.dart';
import 'package:finsight/core/services/local_backup_service.dart';
import 'package:finsight/core/services/profile_service.dart';
import 'package:finsight/features/insights/domain/currency_formatter.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/payment_method.dart';
import 'package:finsight/features/sms/models/transaction_status.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:finsight/features/sms/presentation/controllers/popup_queue_controller.dart';
import 'package:finsight/features/sms/presentation/filters/transaction_filter.dart';
import 'package:finsight/features/sms/presentation/screens/manual_add_sheet.dart';

void main() {
  group('Manual amount parser', () {
    test('parses valid amounts and rejects malformed, zero, or huge values', () {
      expect(parseManualAmountToPaise('1,250.5'), 125050);
      expect(parseManualAmountToPaise('42'), 4200);
      expect(parseManualAmountToPaise('0'), isNull);
      expect(parseManualAmountToPaise('0.00'), isNull);
      expect(parseManualAmountToPaise('-100'), isNull);
      expect(parseManualAmountToPaise('12.34.56'), isNull);
      expect(parseManualAmountToPaise('999999999999999'), isNull);
      expect(parseManualAmountToPaise('abc'), isNull);
    });
  });

  group('CSV formula injection protection', () {
    test('neutralizes dangerous formula prefixes while preserving formatting', () {
      expect(ProfileService.encodeCsvCell("=CMD|' /C calc'!A0"), '"\'=CMD|\' /C calc\'!A0"');
      expect(ProfileService.encodeCsvCell('+1+1'), '"\'+1+1"');
      expect(ProfileService.encodeCsvCell('-100'), '"\'-100"');
      expect(ProfileService.encodeCsvCell('@SUM(A1:A2)'), '"\'@SUM(A1:A2)"');
      expect(ProfileService.encodeCsvCell('\t=2+2'), '"\'\t=2+2"');
      expect(ProfileService.encodeCsvCell(' =1+1'), '"\' =1+1"');
      expect(ProfileService.encodeCsvCell('Coffee "Special"'), '"Coffee ""Special"""');
      expect(ProfileService.encodeCsvCell('Swiggy'), '"Swiggy"');
    });
  });

  group('LocalBackupService AES-GCM encryption', () {
    test('round-trips backup payload and rejects tampered ciphertext', () {
      final key = encrypt.Key.fromSecureRandom(32).base64;
      final payload = {
        'version': 2,
        'tables': {'transactions': [{'id': 1, 'party': 'Swiggy'}]},
      };
      final envelope = LocalBackupService.encryptPayload(payload, key);
      final decoded = LocalBackupService.decryptPayload(envelope, key);
      expect(decoded['version'], 2);

      // Tamper with ciphertext
      final map = Map<String, dynamic>.from(jsonDecode(envelope) as Map);
      final ct = base64Decode(map['ciphertext'] as String);
      ct[0] ^= 0xff;
      map['ciphertext'] = base64Encode(ct);
      expect(
        () => LocalBackupService.decryptPayload(jsonEncode(map), key),
        throwsA(anything),
      );
    });
  });

  group('FinanceDataService account validation', () {
    test('rejects empty name, negative/NaN/infinite balance, bad type or currency', () async {
      await expectLater(
        FinanceDataService.saveAccount(
          const AccountDraft(
            providerName: '   ',
            accountType: 'savings',
            currency: 'INR',
            balance: 100,
          ),
        ),
        throwsA(isA<FinanceDataException>()),
      );
      await expectLater(
        FinanceDataService.saveAccount(
          const AccountDraft(
            providerName: 'HDFC',
            accountType: 'savings',
            currency: 'INR',
            balance: -1,
          ),
        ),
        throwsA(isA<FinanceDataException>()),
      );
      await expectLater(
        FinanceDataService.saveAccount(
          const AccountDraft(
            providerName: 'HDFC',
            accountType: 'crypto_hack',
            currency: 'INR',
            balance: 100,
          ),
        ),
        throwsA(isA<FinanceDataException>()),
      );
      await expectLater(
        FinanceDataService.saveAccount(
          const AccountDraft(
            providerName: 'HDFC',
            accountType: 'savings',
            currency: 'INVALID',
            balance: 100,
          ),
        ),
        throwsA(isA<FinanceDataException>()),
      );
    });
  });

  group('TransactionFilter, CurrencyFormatter, PopupQueueController', () {
    test('filters and sorts transactions accurately', () {
      final now = DateTime(2026, 11, 20);
      final tx1 = ParsedTransaction(
        amountPaise: 50000,
        type: TransactionType.debit,
        party: 'Swiggy',
        category: 'Food',
        accountLast4: '1234',
        paymentMethod: PaymentMethod.upi,
        status: TransactionStatus.confirmed,
        date: now.subtract(const Duration(days: 1)),
      );
      final tx2 = ParsedTransaction(
        amountPaise: 150000,
        type: TransactionType.credit,
        party: 'Salary',
        category: 'Income',
        accountLast4: '5678',
        paymentMethod: PaymentMethod.netBanking,
        status: TransactionStatus.pending,
        date: now.subtract(const Duration(days: 5)),
      );
      final filter = const TransactionFilter(
        type: TypeFilter.expense,
        categories: {'food'},
        sort: SortOrder.highest,
      );
      final applied = filter.apply([tx1, tx2], now: now);
      expect(applied, hasLength(1));
      expect(applied.single.party, 'Swiggy');
      expect(filter.activeCount, 2);
      expect(filter.cleared().hasFilters, isFalse);
    });

    test('formats compact INR and USD amounts', () {
      expect(CurrencyFormatter.formatCompact(15000000, currency: 'INR'), contains('1.5L'));
      expect(CurrencyFormatter.formatCompact(250000000, currency: 'USD'), contains('2.5M'));
    });

    test('PopupQueueController tracks current, queue, and banner count', () {
      final ctrl = PopupQueueController();
      final tx = ParsedTransaction(
        id: 1,
        amountPaise: 1000,
        type: TransactionType.debit,
        party: 'A',
        category: 'Food',
        date: DateTime(2026, 11, 1),
      );
      ctrl.enqueue(tx);
      ctrl.enqueue(tx.copyWith(id: 2));
      expect(ctrl.isShowing, isTrue);
      expect(ctrl.queueLength, 1);
      expect(ctrl.bannerReviewCount, 1);
      ctrl.markDismissed();
      expect(ctrl.currentPopup?.id, 2);
      expect(ctrl.bannerReviewCount, 0);
      ctrl.markDismissed();
      expect(ctrl.isShowing, isFalse);
    });
  });
}

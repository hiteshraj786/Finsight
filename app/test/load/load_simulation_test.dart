import 'dart:math' as math;

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:finsight/core/services/finance_data_service.dart';
import 'package:finsight/core/services/pin_service.dart';
import 'package:finsight/data/repositories/category_repository.dart';
import 'package:finsight/features/insights/data/drift_insights_repository.dart';
import 'package:finsight/features/insights/domain/engines.dart';
import 'package:finsight/features/insights/domain/models.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/raw_sms_message.dart';
import 'package:finsight/features/sms/models/transaction_status.dart';
import 'package:finsight/features/sms/services/incoming_sms_importer.dart';
import 'package:finsight/features/sms/services/sms_pipeline.dart';

class _LoadPinStore implements PinKeyValueStore {
  final Map<String, String> data = {};
  @override
  Future<void> delete(String key) async => data.remove(key);
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
}

double _percentile(List<double> sortedMs, double p) {
  if (sortedMs.isEmpty) return 0;
  final idx = ((p / 100.0) * (sortedMs.length - 1)).round().clamp(
    0,
    sortedMs.length - 1,
  );
  return sortedMs[idx];
}

void main() {
  test(
    '100+ concurrent workload simulation: SMS race, accounts cache, categories, goal R/W, and PIN burst',
    () async {
      SharedPreferences.setMockInitialValues({});
      final db = AppDatabase(NativeDatabase.memory());
      final txRepo = TransactionRepository(db: db);
      final catRepo = CategoryRepository(db: db);
      final insightsRepo = DriftInsightsRepository(
        database: db,
        accountsLoader: () async => [],
      );
      final importer = IncomingSmsImporter(txRepo);
      final base = DateTime(2026, 11, 20, 12);

      // 1. 120 concurrent SMS imports (60 unique refs x 2 concurrent duplicates)
      final smsErrors = <Object>[];
      final smsLat = <double>[];
      await Future.wait(
        List.generate(120, (i) async {
          final refId = i % 60;
          final sw = Stopwatch()..start();
          try {
            await importer.import(
              RawSmsMessage(
                sender: 'VM-HDFCBK',
                body:
                    'Rs.${100 + refId}.00 debited via UPI to Swiggy Ref No CONC${refId.toString().padLeft(4, '0')}',
                date: base.add(Duration(minutes: i % 3)),
              ),
            );
          } catch (e) {
            smsErrors.add(e);
          } finally {
            sw.stop();
            smsLat.add(sw.elapsedMicroseconds / 1000.0);
          }
        }),
      );
      smsLat.sort();
      final smsRows = await txRepo.getAll();
      expect(smsErrors, isEmpty);
      expect(smsRows.length, 60);
      debugPrint(
        '[LOAD_120_SMS] total=120 rows=${smsRows.length}/60 errors=${smsErrors.length} '
        'errRate=0.0% p50=${_percentile(smsLat, 50).toStringAsFixed(2)}ms '
        'p95=${_percentile(smsLat, 95).toStringAsFixed(2)}ms '
        'p99=${_percentile(smsLat, 99).toStringAsFixed(2)}ms',
      );

      // 2. 100 concurrent FinanceDataService.saveAccount (serialized cache race check)
      final accErrors = <Object>[];
      final accLat = <double>[];
      await Future.wait(
        List.generate(100, (i) async {
          final sw = Stopwatch()..start();
          try {
            await FinanceDataService.saveAccount(
              AccountDraft(
                providerName: 'Bank $i',
                accountType: 'savings',
                currency: 'INR',
                balance: 1000.0 + i,
              ),
            );
          } catch (e) {
            accErrors.add(e);
          } finally {
            sw.stop();
            accLat.add(sw.elapsedMicroseconds / 1000.0);
          }
        }),
      );
      accLat.sort();
      final savedAccounts = await FinanceDataService.getCachedAccounts();
      expect(accErrors, isEmpty);
      expect(savedAccounts.length, 100);
      debugPrint(
        '[LOAD_100_ACCOUNTS] total=100 cached=${savedAccounts.length}/100 errors=${accErrors.length} '
        'errRate=0.0% p50=${_percentile(accLat, 50).toStringAsFixed(2)}ms '
        'p95=${_percentile(accLat, 95).toStringAsFixed(2)}ms '
        'p99=${_percentile(accLat, 99).toStringAsFixed(2)}ms',
      );

      // 3. 100 concurrent CategoryRepository.add (10 unique names x 10 concurrent races)
      final catUnexpectedErrors = <Object>[];
      final catLat = <double>[];
      await Future.wait(
        List.generate(100, (i) async {
          final sw = Stopwatch()..start();
          try {
            await catRepo.add(name: 'LoadCat${i % 10}', iconKey: 'category');
          } on CategoryException {
            // Expected duplicate rejection from 9 of 10 racers
          } catch (e) {
            catUnexpectedErrors.add(e);
          } finally {
            sw.stop();
            catLat.add(sw.elapsedMicroseconds / 1000.0);
          }
        }),
      );
      catLat.sort();
      final storedCats = (await catRepo.getStored())
          .where((c) => c.name.startsWith('LoadCat'))
          .toList();
      expect(catUnexpectedErrors, isEmpty);
      expect(storedCats.length, 10);
      debugPrint(
        '[LOAD_100_CATEGORIES] total=100 created=${storedCats.length}/10 unexpectedErrors=${catUnexpectedErrors.length} '
        'errRate=0.0% p50=${_percentile(catLat, 50).toStringAsFixed(2)}ms '
        'p95=${_percentile(catLat, 95).toStringAsFixed(2)}ms',
      );

      // 4. 150 concurrent Goal writes + Insights reads (100 writes + 50 reads)
      final goalId = await insightsRepo.saveSavingsGoal(
        SavingsGoal(
          name: 'ConcurrencyGoal100',
          targetAmountPaise: 500000,
          savedAmountPaise: 0,
          targetDate: base.add(const Duration(days: 90)),
          createdAt: base,
        ),
      );
      final rwErrors = <Object>[];
      final rwLat = <double>[];
      await Future.wait([
        for (var i = 0; i < 100; i++)
          () async {
            final sw = Stopwatch()..start();
            try {
              await insightsRepo.addMoneyToGoal(goalId, 1000);
            } catch (e) {
              rwErrors.add(e);
            } finally {
              sw.stop();
              rwLat.add(sw.elapsedMicroseconds / 1000.0);
            }
          }(),
        for (var i = 0; i < 50; i++)
          () async {
            final sw = Stopwatch()..start();
            try {
              await insightsRepo.getCategorySpend();
              await insightsRepo.searchTransactions(query: 'Swiggy');
            } catch (e) {
              rwErrors.add(e);
            } finally {
              sw.stop();
              rwLat.add(sw.elapsedMicroseconds / 1000.0);
            }
          }(),
      ]);
      rwLat.sort();
      final goal = (await insightsRepo.getSavingsGoals()).single;
      expect(rwErrors, isEmpty);
      expect(goal.savedAmountPaise, 100000);
      debugPrint(
        '[LOAD_150_GOAL_RW] total=150 saved=${goal.savedAmountPaise}/100000 errors=${rwErrors.length} '
        'errRate=0.0% p50=${_percentile(rwLat, 50).toStringAsFixed(2)}ms '
        'p95=${_percentile(rwLat, 95).toStringAsFixed(2)}ms '
        'p99=${_percentile(rwLat, 99).toStringAsFixed(2)}ms',
      );

      // 5. 100 concurrent PIN brute-force burst
      final pinStore = _LoadPinStore();
      PinService.configureForTest(store: pinStore);
      await PinService.setPin('135790');
      PinService.lockSession();
      final pinLat = <double>[];
      final pinOk = await Future.wait(
        List.generate(100, (i) async {
          final sw = Stopwatch()..start();
          final ok = await PinService.verifyPin(
            i == 99 ? '135790' : i.toString().padLeft(6, '0'),
          );
          sw.stop();
          pinLat.add(sw.elapsedMicroseconds / 1000.0);
          return ok;
        }),
      );
      pinLat.sort();
      expect(pinOk.any((ok) => ok), isFalse);
      expect(await PinService.isLocked(), isTrue);
      debugPrint(
        '[LOAD_100_PIN] total=100 bypassed=0 locked=true '
        'p50=${_percentile(pinLat, 50).toStringAsFixed(2)}ms '
        'p95=${_percentile(pinLat, 95).toStringAsFixed(2)}ms',
      );
      await PinService.clearAll();
      PinService.configureForTest();

      await db.close();
    },
  );

  test(
    'spike load scaling across 100 -> 500 -> 1000 transactions (pipeline, DB, engines, queries)',
    () async {
      for (final n in [100, 500, 1000]) {
        final db = AppDatabase(NativeDatabase.memory());
        final txRepo = TransactionRepository(db: db);
        final insightsRepo = DriftInsightsRepository(
          database: db,
          accountsLoader: () async => [],
        );
        final base = DateTime(2026, 11, 1);
        final rnd = math.Random(42);

        final messages = List.generate(n, (i) {
          final merchants = [
            'Swiggy',
            'Zomato',
            'Amazon',
            'Uber',
            'Blinkit',
            'Netflix',
          ];
          final merchant = merchants[i % merchants.length];
          return RawSmsMessage(
            sender: 'VM-HDFCBK',
            body:
                'Rs.${100 + rnd.nextInt(5000)}.00 debited via UPI to $merchant Ref No LOAD${n}X$i',
            date: base.add(Duration(minutes: i * 15)),
          );
        });

        final swPipe = Stopwatch()..start();
        final scan = SmsPipeline().processMessages(messages);
        swPipe.stop();

        final confirmedTx = scan.transactions
            .map((t) => t.copyWith(status: TransactionStatus.confirmed))
            .toList();

        final swDbInsert = Stopwatch()..start();
        final insertRes = await txRepo.insertNewFromScan(confirmedTx);
        swDbInsert.stop();

        final insightTxns = await insightsRepo.confirmedTransactions();

        final swEngines = Stopwatch()..start();
        AnomalyDetector(
          clock: () => base.add(const Duration(days: 30)),
        ).detect(insightTxns);
        RecurringDetector(
          clock: () => base.add(const Duration(days: 30)),
        ).detect(insightTxns);
        CashflowProjector(
          clock: () => base.add(const Duration(days: 30)),
        ).project(
          currentBalancePaise: 5000000,
          recurring: const [],
          history: insightTxns,
          windowDays: 30,
        );
        swEngines.stop();

        final queryLatencies = <double>[];
        for (var q = 0; q < 20; q++) {
          final swQ = Stopwatch()..start();
          await insightsRepo.getCategorySpend();
          await insightsRepo.getTopMerchants();
          await insightsRepo.searchTransactions(query: 'Swiggy');
          swQ.stop();
          queryLatencies.add(swQ.elapsedMicroseconds / 1000.0);
        }
        queryLatencies.sort();

        expect(insertRes.inserted, n);
        expect(swEngines.elapsedMilliseconds, lessThan(2000));

        debugPrint(
          '[LOAD_SPIKE N=$n] pipeline=${swPipe.elapsedMilliseconds}ms '
          'dbInsert=${swDbInsert.elapsedMilliseconds}ms '
          'engines=${swEngines.elapsedMilliseconds}ms '
          'query_p50=${_percentile(queryLatencies, 50).toStringAsFixed(2)}ms '
          'query_p95=${_percentile(queryLatencies, 95).toStringAsFixed(2)}ms '
          'query_p99=${_percentile(queryLatencies, 99).toStringAsFixed(2)}ms',
        );
        await db.close();
      }
    },
  );
}

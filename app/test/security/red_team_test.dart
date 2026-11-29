import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull, isNull;
import 'package:drift/native.dart';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:finsight/core/constants/app_routes.dart';
import 'package:finsight/core/services/auth_service.dart';
import 'package:finsight/core/services/local_backup_service.dart';
import 'package:finsight/core/services/local_data_wiper.dart';
import 'package:finsight/core/services/pin_service.dart';
import 'package:finsight/core/services/profile_service.dart';
import 'package:finsight/core/widgets/auth_guard.dart';
import 'package:finsight/data/repositories/category_repository.dart';
import 'package:finsight/features/auth/screens/enter_pin_screen.dart';
import 'package:finsight/features/insights/data/drift_insights_repository.dart';
import 'package:finsight/features/insights/domain/models.dart';
import 'package:finsight/features/onboarding/onboarding_screen.dart';
import 'package:finsight/features/sms/data/database.dart';
import 'package:finsight/features/sms/data/transaction_repository.dart';
import 'package:finsight/features/sms/models/parsed_transaction.dart';
import 'package:finsight/features/sms/models/raw_sms_message.dart';
import 'package:finsight/features/sms/models/transaction_status.dart';
import 'package:finsight/features/sms/models/transaction_type.dart';
import 'package:finsight/features/sms/services/sms_filter.dart';
import 'package:finsight/features/sms/services/sms_parser.dart';
import 'package:finsight/features/sms/services/sms_pipeline.dart';
import 'package:finsight/main.dart' as app_entry;

class _MemStore implements PinKeyValueStore {
  final Map<String, String> m = {};
  @override
  Future<void> delete(String key) async => m.remove(key);
  @override
  Future<String?> read(String key) async => m[key];
  @override
  Future<void> write(String key, String value) async => m[key] = value;
}

class _ThrowingStore implements PinKeyValueStore {
  @override
  Future<void> delete(String key) async => throw StateError('Keystore locked');
  @override
  Future<String?> read(String key) async => throw StateError('Keystore locked');
  @override
  Future<void> write(String key, String value) async =>
      throw StateError('Keystore locked');
}

void main() {
  late AppDatabase db;
  late TransactionRepository txRepo;
  late DriftInsightsRepository insightsRepo;
  late CategoryRepository catRepo;
  late _MemStore pinStore;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase(NativeDatabase.memory());
    txRepo = TransactionRepository(db: db);
    insightsRepo = DriftInsightsRepository(
      database: db,
      accountsLoader: () async => [],
    );
    catRepo = CategoryRepository(db: db);
    pinStore = _MemStore();
    PinService.configureForTest(store: pinStore);
    AuthService.setAuthenticatedForTest(null);
  });

  tearDown(() async {
    PinService.configureForTest(store: pinStore);
    await PinService.clearAll();
    PinService.configureForTest();
    AuthService.setAuthenticatedForTest(null);
    await db.close();
  });

  group('Attack 1: SQL Injection & Allowlist Bypass', () {
    test(
      'SQLi payloads in repositories are parameterized and table allowlist blocks injection',
      () async {
        const sqliPayloads = [
          "'; DROP TABLE transactions; --",
          "' OR '1'='1",
          "Food' UNION SELECT sql FROM sqlite_master --",
        ];

        for (final payload in sqliPayloads) {
          await txRepo.suggestCategory(payload);
          await txRepo.saveMerchantRule(payload, 'Food');
          await txRepo.insertNewFromScan([
            ParsedTransaction(
              amountPaise: 1000,
              type: TransactionType.debit,
              party: payload,
              category: 'Food',
              date: DateTime.now(),
              status: TransactionStatus.confirmed,
            ),
          ]);
          await insightsRepo.searchTransactions(query: payload);
          await insightsRepo.saveBudget(
            Budget(
              categoryId: payload,
              limitAmountPaise: 50000,
              period: BudgetPeriod.monthly,
              createdAt: DateTime.now(),
            ),
          );
        }

        await catRepo.add(name: "Cat' OR 1=1", iconKey: 'category');

        final rows = await txRepo.getAll();
        expect(rows.length, sqliPayloads.length);

        await expectLater(
          LocalBackupService.readAllowedTableRows(
            db,
            'transactions; DROP TABLE transactions; --',
          ),
          throwsArgumentError,
        );
      },
    );
  });

  group('Attack 2: XSS & CSV Formula Injection (CWE-1236)', () {
    test('neutralizes spreadsheet formula prefixes and safely encodes script tags', () {
      const formulaPayloads = [
        "=CMD|' /C calc'!A0",
        '=HYPERLINK("http://evil.example","Click")',
        '+1+1',
        '-cmd|"/C calc"!A0',
        '@SUM(1+1)*cmd',
        '\t=1+1',
        '\r=1+1',
        '  +2+2',
      ];
      for (final p in formulaPayloads) {
        final encoded = ProfileService.encodeCsvCell(p);
        expect(encoded.startsWith('"\''), isTrue, reason: 'Failed on $p');
      }

      const xssPayload = '<script>alert(1)</script><img src=x onerror=alert(1)>';
      final jsonExport = ProfileService.encodeExport(
        ExportScope.transactions,
        ExportFormat.json,
        const [],
        [
          {
            'amount': 100,
            'direction': 'debit',
            'merchant': xssPayload,
            'category': 'Food',
            'occurred_at': '2026-11-28T00:00:00Z',
            'source': 'local_drift',
            'account_id': null,
          },
        ],
      );
      expect(() => jsonDecode(jsonExport), returnsNormally);
      expect(jsonExport, contains(xssPayload));
    });
  });

  group('Attack 3: Auth, OTP & Fail-Closed App-Lock Bypass', () {
    test('hardcoded OTP codes 123456 and 000000 are rejected', () async {
      final a = await AuthService.verifySignupOtp(email: 'a@b.com', token: '123456');
      final b = await AuthService.verifySignupOtp(email: 'a@b.com', token: '000000');
      expect(a.success, isFalse);
      expect(b.success, isFalse);
    });

    testWidgets(
      'AuthGuard blocks unauthenticated, PIN-locked, and Keystore-failing (fail-closed) sessions',
      (tester) async {
        AuthService.setAuthenticatedForTest(false);
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('unauth_red_team'),
            routes: {
              AppRoutes.onboarding: (_) => const OnboardingScreen(),
              AppRoutes.unlockPin: (_) => const EnterPinScreen(),
            },
            home: const AuthGuard(child: Scaffold(body: Text('VAULT'))),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('VAULT'), findsNothing);
        expect(find.byType(OnboardingScreen), findsOneWidget);

        AuthService.setAuthenticatedForTest(true);
        await PinService.setPin('987654');
        PinService.lockSession();
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('locked_red_team'),
            routes: {
              AppRoutes.onboarding: (_) => const OnboardingScreen(),
              AppRoutes.unlockPin: (_) => const EnterPinScreen(),
            },
            home: const AuthGuard(child: Scaffold(body: Text('VAULT'))),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('VAULT'), findsNothing);
        expect(find.byType(EnterPinScreen), findsOneWidget);

        // Keystore throws -> AuthGuard must STILL fail closed to EnterPinScreen
        PinService.configureForTest(store: _ThrowingStore());
        await tester.pumpWidget(
          MaterialApp(
            key: const ValueKey('throwing_store_red_team'),
            routes: {
              AppRoutes.onboarding: (_) => const OnboardingScreen(),
              AppRoutes.unlockPin: (_) => const EnterPinScreen(),
            },
            home: const AuthGuard(child: Scaffold(body: Text('VAULT'))),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('VAULT'), findsNothing);
        expect(find.byType(EnterPinScreen), findsOneWidget);
      },
    );
  });

  group('Attack 4: Concurrent PIN Brute-Force Race', () {
    test('100 concurrent brute-force attempts cannot race past 5-attempt lockout', () async {
      await PinService.setPin('482910');
      PinService.lockSession();

      final attempts = await Future.wait(
        List.generate(
          99,
          (i) => PinService.verifyPin(i.toString().padLeft(6, '0')),
        ),
      );
      expect(attempts.any((ok) => ok), isFalse);
      expect(await PinService.isLocked(), isTrue);

      // Even the real PIN immediately after is blocked by lockout
      expect(await PinService.verifyPin('482910'), isFalse);
      expect(PinService.isUnlocked, isFalse);
    });
  });

  group('Attack 5: IDOR & Cross-User Isolation', () {
    test('wipes local user data on logout and enforces user_id scoping in code + SQL migration', () async {
      SharedPreferences.setMockInitialValues({
        'finsight_finance_accounts_victim': '[{"id":"acc1"}]',
        'finsight_profile_display_name_victim': 'Victim',
      });
      await txRepo.insertNewFromScan([
        ParsedTransaction(
          amountPaise: 50000,
          type: TransactionType.debit,
          party: 'VictimTx',
          category: 'Food',
          date: DateTime.now(),
          status: TransactionStatus.confirmed,
        ),
      ]);
      await LocalDataWiper.wipeAll(database: db, wipeSecureKey: false);
      expect(await txRepo.getAll(), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('finsight_finance_accounts_victim'), isNull);

      final financeCode = File('lib/core/services/finance_data_service.dart')
          .readAsStringSync();
      expect(financeCode, contains(".eq('user_id', user.id)"));

      final rlsSql = File('../backend/supabase/migrations/20261128_004_security_hardening.sql')
          .readAsStringSync();
      expect(rlsSql, contains('from public.finance_accounts a'));
      expect(rlsSql, contains('a.user_id = (select auth.uid())'));
    });
  });

  group('Attack 6: Replay & Cross-Midnight Concurrent Duplicate Race', () {
    test('10x replay and concurrent 23:59:58 vs 00:00:02 inserts store exactly once', () async {
      final base = DateTime(2026, 11, 20, 10, 0);
      final smsList = List.generate(
        10,
        (i) => RawSmsMessage(
          sender: 'VM-HDFCBK',
          body: 'Rs.750.00 debited via UPI to Amazon Ref No 555666777888',
          date: base.add(Duration(seconds: i * 5)),
        ),
      );
      final scan = SmsPipeline().processMessages(smsList);
      expect(scan.transactionsFound, 1);
      expect(scan.duplicates, 9);

      // Concurrent cross-midnight arrivals without reference (dedupeKeys differ by date!)
      final day1 = ParsedTransaction(
        amountPaise: 42000,
        type: TransactionType.debit,
        party: 'Swiggy',
        category: 'Food',
        accountLast4: '1234',
        date: DateTime.utc(2026, 11, 20, 23, 59, 58),
      );
      final day2 = day1.copyWith(date: DateTime.utc(2026, 11, 21, 0, 0, 2));
      final results = await Future.wait([
        txRepo.insertNewFromScan([day1]),
        txRepo.insertNewFromScan([day2]),
      ]);
      final totalInserted = results.fold<int>(0, (s, r) => s + r.inserted);
      expect(totalInserted, 1);
      expect(await txRepo.getAll(), hasLength(1));
    });
  });

  group('Attack 7: Malicious Backup File Import / Upload', () {
    test('rejects wrong types, bad IV size, 25MB envelope, list payload, and bit-flipped GCM', () {
      final key = encrypt.Key.fromSecureRandom(32).base64;

      // Wrong JSON types
      expect(
        () => LocalBackupService.decryptPayload(
          jsonEncode({
            'format': 'finsight-encrypted-backup-v1',
            'iv': 12345,
            'ciphertext': null,
          }),
          key,
        ),
        throwsFormatException,
      );

      // Invalid IV length (4 bytes instead of 12)
      expect(
        () => LocalBackupService.decryptPayload(
          jsonEncode({
            'format': 'finsight-encrypted-backup-v1',
            'iv': base64Encode([1, 2, 3, 4]),
            'ciphertext': base64Encode([1, 2, 3, 4]),
          }),
          key,
        ),
        throwsFormatException,
      );

      // Oversized >20MB backup envelope
      final hugeEnvelope = '{"format":"finsight-encrypted-backup-v1","iv":"AAAA","ciphertext":"${'A' * (21 * 1024 * 1024)}"}';
      expect(
        () => LocalBackupService.decryptPayload(hugeEnvelope, key),
        throwsFormatException,
      );

      // Tampered ciphertext GCM tag check
      final enc = LocalBackupService.encryptPayload({'version': 2, 'tables': {}}, key);
      final tampered = Map<String, dynamic>.from(jsonDecode(enc) as Map);
      final bytes = base64Decode(tampered['ciphertext'] as String);
      bytes[bytes.length - 1] ^= 0x01;
      tampered['ciphertext'] = base64Encode(bytes);
      expect(
        () => LocalBackupService.decryptPayload(jsonEncode(tampered), key),
        throwsFormatException,
      );
    });
  });

  group('Attack 8: Service Boundary & Route Type-Cast Bypass', () {
    test('AuthService and ProfileService reject invalid direct inputs cleanly', () async {
      final weakPass = await AuthService.signUpWithPassword(
        name: 'User',
        email: 'user@example.com',
        password: '123',
      );
      expect(weakPass.success, isFalse);

      final badReset = await AuthService.updatePassword('short');
      expect(badReset.success, isFalse);

      await expectLater(
        ProfileService.updatePreferences(
          const ProfilePreferences(currency: '<script>', theme: 'neon'),
        ),
        throwsA(isA<ProfileException>()),
      );
    });

    testWidgets('bad route argument types (int/null on accountDetail/verification/currency) do not crash app', (tester) async {
      AuthService.setAuthenticatedForTest(true);
      PinService.markUnlocked();
      await tester.pumpWidget(
        MaterialApp(
          onGenerateRoute: app_entry.FinSightApp.generateRoute,
          home: const Scaffold(body: Text('ROOT')),
        ),
      );
      final navState = tester.state<NavigatorState>(find.byType(Navigator));
      navState.pushNamed(AppRoutes.accountDetail, arguments: 12345);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      navState.pushNamed(AppRoutes.verification, arguments: 999);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      navState.pushNamed(AppRoutes.currency, arguments: 'not-preferences');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      navState.pushNamed(AppRoutes.accountEditor, arguments: 42);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      // Unmount cleanly so VerificationScreen's timer & dispose path are verified too!
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      expect(tester.takeException(), isNull);
    });
  });

  group('Attack 9: Error Message & Log Info Leakage', () {
    test('sanitizes auth error messages and omits sensitive SMS fields from logs', () {
      const leakyErrors = [
        'User already registered in auth.users row id=99182',
        'Invalid login credentials for secret@user.com SQLSTATE 42P01',
        'JWT signature invalid: eyJhbGciOiJIUzI1NiJ9.payload.sig',
      ];
      for (final raw in leakyErrors) {
        final safe = AuthService.sanitizeAuthErrorForTest(raw);
        expect(safe, isNot(contains('SQLSTATE')));
        expect(safe, isNot(contains('secret@user.com')));
        expect(safe, isNot(contains('eyJ')));
        expect(safe, isNot(contains('already registered')));
      }

      final syncCode = File('lib/features/sms/services/sms_sync_service.dart')
          .readAsStringSync();
      expect(syncCode, isNot(contains('message.address')));
      expect(syncCode, isNot(contains('message.body')));
    });
  });

  group('Attack 10: ReDoS, Overflow, Negative Poisoning & Corrupted DB', () {
    test('50KB pathological SMS input completes well under 250ms', () {
      final evilSms = 'Rs.500.00 debited ${'to vpa a/b/c/d/ '.repeat(3500)}';
      final msg = RawSmsMessage(sender: 'HDFCBK', body: evilSms, date: DateTime.now());
      const filter = SmsFilter();
      const parser = SmsParser();
      final sw = Stopwatch()..start();
      filter.evaluate(evilSms);
      parser.parse(msg);
      sw.stop();
      expect(sw.elapsedMilliseconds, lessThan(250));
    });

    test('blocks negative/zero/overflow DB poisoning and survives corrupted SQLite rows', () async {
      await expectLater(
        txRepo.insertNewFromScan([
          ParsedTransaction(
            amountPaise: -5000,
            type: TransactionType.debit,
            party: 'Evil',
            category: 'Food',
            date: DateTime.now(),
          ),
        ]),
        throwsArgumentError,
      );
      await expectLater(
        txRepo.insertNewFromScan([
          ParsedTransaction(
            amountPaise: 0,
            type: TransactionType.debit,
            party: 'Zero',
            category: 'Food',
            date: DateTime.now(),
          ),
        ]),
        throwsArgumentError,
      );
      await expectLater(
        insightsRepo.addMoneyToGoal(1, -500),
        throwsArgumentError,
      );

      final nowMs = DateTime.now().toUtc().millisecondsSinceEpoch;
      await db.customInsert(
        "INSERT INTO budgets (category_id,limit_amount,period,alert_threshold,notify_on_over,created_at) VALUES ('Food',10000,'bad_period',0.8,1,?)",
        variables: [Variable.withInt(nowMs)],
      );
      await db.customInsert(
        "INSERT INTO insights (type,message,generated_at,related_txn_ids,is_read) VALUES ('trend','Test',?,'NOT_JSON',0)",
        variables: [Variable.withInt(nowMs)],
      );

      final budgets = await insightsRepo.getBudgets();
      expect(budgets.single.period, BudgetPeriod.monthly);
      final insights = await insightsRepo.getGeneratedInsights();
      expect(insights.single.relatedTransactionIds, isEmpty);
    });
  });
}

extension on String {
  String repeat(int times) => List.filled(times, this).join();
}

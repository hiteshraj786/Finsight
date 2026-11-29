import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:finsight/core/services/auth_service.dart';
import 'package:finsight/core/services/pin_service.dart';

class _InMemoryPinStore implements PinKeyValueStore {
  final Map<String, String> data = {};

  @override
  Future<void> delete(String key) async => data.remove(key);

  @override
  Future<String?> read(String key) async => data[key];

  @override
  Future<void> write(String key, String value) async => data[key] = value;
}

void main() {
  group('PinService PBKDF2, lockout, and session unlock', () {
    late _InMemoryPinStore store;
    late DateTime now;

    setUp(() {
      store = _InMemoryPinStore();
      now = DateTime(2026, 11, 28, 12, 0);
      PinService.configureForTest(store: store, clock: () => now);
    });

    tearDown(() async {
      await PinService.clearAll();
      PinService.configureForTest();
    });

    test('sets 6-digit PBKDF2 hash, verifies, and rejects bad formats', () async {
      expect(await PinService.setPin('1234'), isFalse);
      expect(await PinService.setPin('abcdef'), isFalse);
      expect(await PinService.setPin('654321'), isTrue);
      expect(PinService.isUnlocked, isTrue);

      PinService.lockSession();
      expect(PinService.isUnlocked, isFalse);
      expect(await PinService.hasPin(), isTrue);

      expect(await PinService.verifyPin('000000'), isFalse);
      expect(PinService.isUnlocked, isFalse);

      expect(await PinService.verifyPin('654321'), isTrue);
      expect(PinService.isUnlocked, isTrue);
      // Verify v3 PBKDF2 key was stored (not legacy v2)
      expect(store.data.containsKey('user_security_pin_hash_v3'), isTrue);
      expect(store.data.containsKey('user_security_pin_hash_v2'), isFalse);
    });

    test('migrates legacy v2 SHA-256 PIN to v3 PBKDF2 on valid verify', () async {
      const salt = 'test-salt';
      final legacyHash = sha256.convert(utf8.encode('$salt:246810')).toString();
      store.data['user_security_pin_salt_v2'] = salt;
      store.data['user_security_pin_hash_v2'] = legacyHash;

      expect(await PinService.verifyPin('246810'), isTrue);
      expect(store.data.containsKey('user_security_pin_hash_v3'), isTrue);
      expect(store.data.containsKey('user_security_pin_hash_v2'), isFalse);
    });

    test('enforces 5-attempt lockout with escalating duration', () async {
      await PinService.setPin('112233');
      PinService.lockSession();

      for (var i = 0; i < 5; i++) {
        expect(await PinService.verifyPin('999999'), isFalse);
      }
      expect(await PinService.isLocked(), isTrue);
      expect(await PinService.lockoutRemaining(), const Duration(minutes: 5));
      // Even correct PIN is rejected while locked
      expect(await PinService.verifyPin('112233'), isFalse);

      // Advance 6 minutes -> first lockout expires, tier remains escalated
      now = now.add(const Duration(minutes: 6));
      expect(await PinService.isLocked(), isFalse);

      for (var i = 0; i < 5; i++) {
        await PinService.verifyPin('999999');
      }
      expect(await PinService.lockoutRemaining(), const Duration(minutes: 15));
    });
  });

  group('AuthService OTP backdoor removal & validation', () {
    test('rejects 123456 and 000000 when Supabase is unconfigured or failing', () async {
      final res1 = await AuthService.verifySignupOtp(
        email: 'user+test@example.finance',
        token: '123456',
      );
      expect(res1.success, isFalse);

      final res2 = await AuthService.verifySignupOtp(
        email: 'user@example.com',
        token: '000000',
      );
      expect(res2.success, isFalse);

      final resBad = await AuthService.verifySignupOtp(
        email: 'not-an-email',
        token: '12ab',
      );
      expect(resBad.success, isFalse);
    });

    test('email validator supports + tags and long TLDs while rejecting spaces', () {
      expect(AuthService.isValidEmail('hitesh+finsight@company.finance'), isTrue);
      expect(AuthService.isValidEmail('bad email@test.com'), isFalse);
      expect(AuthService.isValidEmail('missing@tld'), isFalse);
    });
  });
}

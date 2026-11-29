import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

abstract class PinKeyValueStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class _SecurePinStore implements PinKeyValueStore {
  const _SecurePinStore();
  static const _storage = FlutterSecureStorage();

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// Local application-lock PIN. It is not an authentication credential and is
/// only available after Supabase has established a valid user session.
class PinService {
  static const _pinHashKeyV2 = 'user_security_pin_hash_v2';
  static const _pinHashKeyV3 = 'user_security_pin_hash_v3';
  static const _pinSaltKey = 'user_security_pin_salt_v2';
  static const _attemptsKey = 'pin_failed_attempts_v2';
  static const _lockedUntilKey = 'pin_locked_until_v2';
  static const _lockoutTierKey = 'pin_lockout_tier_v2';
  static const _maximumAttempts = 5;
  static const _pbkdf2Iterations = 10000;
  static const _lockoutDurations = [
    Duration(minutes: 5),
    Duration(minutes: 15),
    Duration(minutes: 30),
  ];

  static PinKeyValueStore _store = const _SecurePinStore();
  static DateTime Function() _clock = DateTime.now;
  static bool _unlockedForSession = false;
  static Future<void>? _activeTail;

  static Future<T> _serialized<T>(Future<T> Function() action) async {
    final prev = _activeTail;
    final gate = Completer<void>();
    _activeTail = gate.future;
    if (prev != null) {
      await prev;
    }
    try {
      return await action();
    } finally {
      if (identical(_activeTail, gate.future)) {
        _activeTail = null;
      }
      gate.complete();
    }
  }

  static bool get isUnlocked => _unlockedForSession;

  static void markUnlocked() {
    _unlockedForSession = true;
  }

  static void lockSession() {
    _unlockedForSession = false;
  }

  @visibleForTesting
  static void configureForTest({
    PinKeyValueStore? store,
    DateTime Function()? clock,
  }) {
    assert(() {
      _store = store ?? const _SecurePinStore();
      _clock = clock ?? DateTime.now;
      return true;
    }());
  }

  static Future<bool> setPin(String pin) => _serialized(() async {
    if (!RegExp(r'^\d{6}$').hasMatch(pin)) return false;
    final salt = List<int>.generate(32, (_) => Random.secure().nextInt(256));
    final encodedSalt = base64UrlEncode(salt);
    final hash = _pbkdf2Hash(pin, encodedSalt);
    await _store.write(_pinSaltKey, encodedSalt);
    await _store.write(_pinHashKeyV3, hash);
    await _store.delete(_pinHashKeyV2);
    await _resetFailures(clearTier: true);
    _unlockedForSession = true;
    return true;
  });

  static Future<bool> verifyPin(String enteredPin) => _serialized(() async {
    if (await isLocked()) return false;
    if (!RegExp(r'^\d{6}$').hasMatch(enteredPin)) {
      if (enteredPin.isNotEmpty) {
        await _recordFailure();
      }
      return false;
    }

    final salt = await _store.read(_pinSaltKey);
    final storedV3 = await _store.read(_pinHashKeyV3);
    bool valid = false;
    if (salt != null && storedV3 != null) {
      final candidate = _pbkdf2Hash(enteredPin, salt);
      valid = _constantTimeEquals(candidate, storedV3);
    } else {
      final storedV2 = await _store.read(_pinHashKeyV2);
      if (salt != null && storedV2 != null) {
        final legacyCandidate = _legacyHash(enteredPin, salt);
        valid = _constantTimeEquals(legacyCandidate, storedV2);
        if (valid) {
          // Transparently upgrade legacy SHA-256 hash to PBKDF2-HMAC-SHA256.
          await _store.write(_pinHashKeyV3, _pbkdf2Hash(enteredPin, salt));
          await _store.delete(_pinHashKeyV2);
        }
      }
    }

    if (valid) {
      await _resetFailures(clearTier: true);
      _unlockedForSession = true;
    } else {
      await _recordFailure();
    }
    return valid;
  });

  static Future<bool> hasPin({bool failClosed = false}) async {
    try {
      final v3 = await _store.read(_pinHashKeyV3);
      if (v3 != null && v3.isNotEmpty) return true;
      final v2 = await _store.read(_pinHashKeyV2);
      return v2 != null && v2.isNotEmpty;
    } catch (_) {
      // Security callers (AuthGuard) pass failClosed=true so a storage
      // failure keeps the app locked instead of bypassing PIN protection.
      return failClosed;
    }
  }

  static Future<bool> isLocked() async {
    try {
      final rawUntil = await _store.read(_lockedUntilKey);
      final lockedUntil = rawUntil == null ? null : int.tryParse(rawUntil);
      if (lockedUntil == null) return false;
      if (_clock().millisecondsSinceEpoch >= lockedUntil) {
        await _resetFailures(clearTier: false);
        return false;
      }
      return true;
    } catch (_) {
      // Fail closed if secure storage cannot be read during lock verification.
      return true;
    }
  }

  static Future<Duration?> lockoutRemaining() async {
    try {
      final rawUntil = await _store.read(_lockedUntilKey);
      final lockedUntil = rawUntil == null ? null : int.tryParse(rawUntil);
      if (lockedUntil == null) return null;
      final milliseconds = lockedUntil - _clock().millisecondsSinceEpoch;
      return milliseconds > 0 ? Duration(milliseconds: milliseconds) : null;
    } catch (_) {
      return null;
    }
  }

  static String _legacyHash(String pin, String salt) =>
      sha256.convert(utf8.encode('$salt:$pin')).toString();

  static String _pbkdf2Hash(String pin, String salt) {
    final hmac = Hmac(sha256, utf8.encode(pin));
    final saltBytes = utf8.encode(salt);
    // Single 32-byte block (DKLen = 32) PBKDF2-HMAC-SHA256.
    final initial = <int>[...saltBytes, 0, 0, 0, 1];
    var u = hmac.convert(initial).bytes;
    final output = List<int>.from(u);
    for (var i = 1; i < _pbkdf2Iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < output.length; j++) {
        output[j] ^= u[j];
      }
    }
    return base64UrlEncode(output);
  }

  static bool _constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    if (aBytes.length != bBytes.length) return false;
    var diff = 0;
    for (var i = 0; i < aBytes.length; i++) {
      diff |= aBytes[i] ^ bBytes[i];
    }
    return diff == 0;
  }

  static Future<void> _recordFailure() async {
    final currentAttempts =
        int.tryParse(await _store.read(_attemptsKey) ?? '') ?? 0;
    final failures = currentAttempts + 1;
    if (failures >= _maximumAttempts) {
      final currentTier =
          int.tryParse(await _store.read(_lockoutTierKey) ?? '') ?? 0;
      final duration =
          _lockoutDurations[currentTier.clamp(0, _lockoutDurations.length - 1)];
      final nextTier = (currentTier + 1).clamp(0, _lockoutDurations.length - 1);
      await _store.write(
        _lockedUntilKey,
        _clock().add(duration).millisecondsSinceEpoch.toString(),
      );
      await _store.write(_attemptsKey, '0');
      await _store.write(_lockoutTierKey, nextTier.toString());
    } else {
      await _store.write(_attemptsKey, failures.toString());
    }
  }

  static Future<void> _resetFailures({required bool clearTier}) async {
    await _store.delete(_attemptsKey);
    await _store.delete(_lockedUntilKey);
    if (clearTier) {
      await _store.delete(_lockoutTierKey);
    }
  }

  static Future<void> clearAll() => _serialized(() async {
    _unlockedForSession = false;
    await _store.delete(_pinHashKeyV2);
    await _store.delete(_pinHashKeyV3);
    await _store.delete(_pinSaltKey);
    await _resetFailures(clearTier: true);
  });
}

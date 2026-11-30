import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart' as crypto;
import 'package:drift/drift.dart';
import 'package:encrypt/encrypt.dart' as encrypt;
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../features/sms/data/database.dart';

class LocalBackupService {
  LocalBackupService._();

  static const _keyName = 'finsight_local_backup_key_v1';
  static const _storage = FlutterSecureStorage();
  static const _allowedTables = <String>{
    'transactions',
    'merchant_rules',
    'app_states',
    'custom_categories',
    'budgets',
    'recurring_patterns',
    'savings_goals',
    'insights',
    'unusual_flags',
    'scheduled_outflows',
    'wishlist_items',
    'splitwise_groups',
    'splitwise_friends',
    'splitwise_expenses',
    'splitwise_settlements',
  };

  /// Parent-first order for replace/merge inserts.
  static const _restoreOrder = <String>[
    'custom_categories',
    'merchant_rules',
    'app_states',
    'transactions',
    'budgets',
    'recurring_patterns',
    'savings_goals',
    'insights',
    'unusual_flags',
    'scheduled_outflows',
    'wishlist_items',
    'splitwise_groups',
    'splitwise_friends',
    'splitwise_expenses',
    'splitwise_settlements',
  ];

  static Future<void> shareEncryptedBackup({AppDatabase? database}) async {
    final key = await _loadOrCreateKey();
    final db = database ?? AppDatabase.instance;
    final payload = await buildBackupPayload(db);
    final envelope = encryptPayload(payload, key);
    final directory = await getTemporaryDirectory();
    final file = File(
      '${directory.path}${Platform.pathSeparator}finsight-backup-${DateTime.now().toUtc().millisecondsSinceEpoch}.finsight',
    );
    await file.writeAsString(envelope, flush: true);
    await Share.shareXFiles([
      XFile(file.path),
    ], subject: 'FinSight encrypted backup');
  }

  static Future<Map<String, dynamic>> buildBackupPayload(
    AppDatabase database,
  ) async {
    return _sanitizePayloadSecrets({
      'version': 3,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'tables': {
        for (final table in _allowedTables) table: await _rows(database, table),
      },
    });
  }

  /// Derives a 32-byte AES-256-GCM key using PBKDF2-HMAC-SHA256 from [passphrase]
  /// and encrypts [payload] into a self-contained v2 backup envelope.
  static String encryptPayloadWithPassphrase(
    Map<String, dynamic> payload,
    String passphrase, {
    int iterations = 60000,
  }) {
    final cleanPass = passphrase;
    if (cleanPass.trim().length < 8) {
      throw ArgumentError('Passphrase must be at least 8 characters.');
    }
    final safeIterations = iterations.clamp(10000, 500000);
    final rng = math.Random.secure();
    final salt = Uint8List.fromList(
      List<int>.generate(16, (_) => rng.nextInt(256)),
    );
    final keyBytes = _derivePbkdf2Key(cleanPass, salt, safeIterations);
    final iv = encrypt.IV.fromSecureRandom(12);
    final encrypter = encrypt.Encrypter(
      encrypt.AES(encrypt.Key(keyBytes), mode: encrypt.AESMode.gcm),
    );
    final sanitizedPayload = _sanitizePayloadSecrets(payload);
    final encrypted = encrypter.encrypt(jsonEncode(sanitizedPayload), iv: iv);
    return jsonEncode({
      'format': 'finsight-encrypted-backup-v2',
      'kdf': 'pbkdf2-hmac-sha256',
      'iterations': safeIterations,
      'salt': base64Encode(salt),
      'iv': iv.base64,
      'ciphertext': encrypted.base64,
    });
  }

  /// Decrypts and verifies integrity of a passphrase-protected v2 backup envelope.
  static Map<String, dynamic> decryptPayloadWithPassphrase(
    String envelopeJson,
    String passphrase,
  ) {
    if (envelopeJson.length > 20 * 1024 * 1024) {
      throw const FormatException('Backup file is too large.');
    }
    final dynamic parsed;
    try {
      parsed = jsonDecode(envelopeJson);
    } catch (_) {
      throw const FormatException('Backup file is not valid JSON.');
    }
    if (parsed is! Map || parsed['format'] != 'finsight-encrypted-backup-v2') {
      throw const FormatException(
        'Unsupported or invalid passphrase backup format.',
      );
    }
    final rawSalt = parsed['salt'];
    final rawIv = parsed['iv'];
    final rawCiphertext = parsed['ciphertext'];
    final rawIterations = parsed['iterations'];
    if (rawSalt is! String ||
        rawIv is! String ||
        rawCiphertext is! String ||
        rawIterations is! int) {
      throw const FormatException('Malformed backup envelope.');
    }
    if (rawIterations < 10000 || rawIterations > 500000) {
      throw const FormatException('Unsupported backup KDF parameters.');
    }
    try {
      final salt = Uint8List.fromList(base64Decode(rawSalt));
      final iv = encrypt.IV.fromBase64(rawIv);
      if (salt.length != 16 || iv.bytes.length != 12) {
        throw const FormatException('Invalid backup cryptographic parameters.');
      }
      final keyBytes = _derivePbkdf2Key(passphrase, salt, rawIterations);
      final encrypter = encrypt.Encrypter(
        encrypt.AES(encrypt.Key(keyBytes), mode: encrypt.AESMode.gcm),
      );
      final decrypted = encrypter.decrypt(
        encrypt.Encrypted.fromBase64(rawCiphertext),
        iv: iv,
      );
      final decoded = jsonDecode(decrypted);
      if (decoded is! Map || decoded['tables'] is! Map) {
        throw const FormatException('Invalid backup payload structure.');
      }
      return _sanitizePayloadSecrets(Map<String, dynamic>.from(decoded));
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException(
        'Incorrect passphrase or corrupted backup file.',
      );
    }
  }

  /// Atomically restores [payload] into [database] inside a single SQLite
  /// transaction. Validates every table and column against live SQLite schemas.
  static Future<void> restoreFromPayload(
    AppDatabase database,
    Map<String, dynamic> payload, {
    required bool replace,
  }) async {
    final rawTables = payload['tables'];
    if (rawTables is! Map) {
      throw const FormatException('Backup payload is missing table data.');
    }

    final tablesMap = Map<String, dynamic>.from(rawTables);

    // Pre-fetch allowed columns per table from live SQLite schema.
    final allowedColumnsByTable = <String, Set<String>>{};
    for (final table in _allowedTables) {
      final pragmaRows = await database
          .customSelect('PRAGMA table_info($table)')
          .get();
      allowedColumnsByTable[table] = {
        for (final r in pragmaRows) r.read<String>('name'),
      };
    }

    await database.transaction(() async {
      if (replace) {
        for (final table in _restoreOrder.reversed) {
          await database.customStatement('DELETE FROM $table');
        }
      }

      for (final table in _restoreOrder) {
        final rawRows = tablesMap[table];
        if (rawRows == null) continue;
        if (rawRows is! List) {
          throw FormatException('Invalid row list for table $table.');
        }
        final validCols = allowedColumnsByTable[table] ?? const <String>{};
        if (validCols.isEmpty) continue;

        for (final item in rawRows) {
          if (item is! Map) {
            throw FormatException('Invalid row entry in table $table.');
          }
          final row = Map<String, dynamic>.from(item);

          // Defense-in-depth: never restore OAuth/API token keys from backup.
          if (table == 'app_states') {
            final stateKey = row['key']?.toString().toLowerCase() ?? '';
            if (stateKey.contains('token') || stateKey.contains('oauth')) {
              continue;
            }
          }

          if (!replace && await _shouldSkipMergeRow(database, table, row)) {
            continue;
          }

          final cols = <String>[];
          final args = <Object?>[];
          for (final entry in row.entries) {
            if (!validCols.contains(entry.key)) continue;
            // On merge, avoid auto-increment ID collisions on Phase 1/2 integer IDs.
            if (!replace &&
                entry.key == 'id' &&
                _hasAutoIncrementIntId(table)) {
              continue;
            }
            final val = entry.value;
            if (val is Map || val is List) continue;
            cols.add(entry.key);
            args.add(val);
          }
          if (cols.isEmpty) continue;

          final placeholders = List<String>.filled(cols.length, '?').join(', ');
          final verb = replace ? 'INSERT OR REPLACE' : 'INSERT OR IGNORE';
          await database.customStatement(
            '$verb INTO $table (${cols.join(', ')}) VALUES ($placeholders)',
            args,
          );
        }
      }

      if (replace) {
        await database.seedBuiltInCategories();
      }
    });
  }

  static bool _hasAutoIncrementIntId(String table) {
    return table == 'transactions' ||
        table == 'merchant_rules' ||
        table == 'custom_categories' ||
        table == 'budgets' ||
        table == 'recurring_patterns' ||
        table == 'savings_goals' ||
        table == 'insights' ||
        table == 'unusual_flags';
  }

  static Future<bool> _shouldSkipMergeRow(
    AppDatabase db,
    String table,
    Map<String, dynamic> row,
  ) async {
    switch (table) {
      case 'budgets':
        final cat = row['category_id']?.toString() ?? '';
        final period = row['period']?.toString() ?? '';
        final limit = row['limit_amount'];
        final found = await db
            .customSelect(
              'SELECT 1 FROM budgets WHERE category_id = ? AND period = ? AND limit_amount = ? LIMIT 1',
              variables: [
                _var(cat),
                _var(period),
                _var(limit),
              ],
            )
            .get();
        return found.isNotEmpty;
      case 'recurring_patterns':
        final merchant = row['merchant']?.toString() ?? '';
        final amount = row['amount'];
        final found = await db
            .customSelect(
              'SELECT 1 FROM recurring_patterns WHERE merchant = ? AND amount = ? LIMIT 1',
              variables: [_var(merchant), _var(amount)],
            )
            .get();
        return found.isNotEmpty;
      case 'savings_goals':
        final name = row['name']?.toString() ?? '';
        final target = row['target_amount'];
        final found = await db
            .customSelect(
              'SELECT 1 FROM savings_goals WHERE name = ? AND target_amount = ? LIMIT 1',
              variables: [_var(name), _var(target)],
            )
            .get();
        return found.isNotEmpty;
      case 'insights':
        final type = row['type']?.toString() ?? '';
        final msg = row['message']?.toString() ?? '';
        final found = await db
            .customSelect(
              'SELECT 1 FROM insights WHERE type = ? AND message = ? LIMIT 1',
              variables: [_var(type), _var(msg)],
            )
            .get();
        return found.isNotEmpty;
      default:
        return false;
    }
  }

  static Map<String, dynamic> _sanitizePayloadSecrets(
    Map<String, dynamic> payload,
  ) {
    final rawTables = payload['tables'];
    if (rawTables is! Map) return payload;
    final cleanTables = Map<String, dynamic>.from(rawTables);
    final rawStates = cleanTables['app_states'];
    if (rawStates is List) {
      cleanTables['app_states'] = rawStates.where((item) {
        if (item is! Map) return false;
        final k = item['key']?.toString().toLowerCase() ?? '';
        return !k.contains('token') && !k.contains('oauth');
      }).toList();
    }
    return <String, dynamic>{...payload, 'tables': cleanTables};
  }

  static Uint8List _derivePbkdf2Key(
    String passphrase,
    Uint8List salt,
    int iterations,
  ) {
    final hmac = crypto.Hmac(crypto.sha256, utf8.encode(passphrase));
    const dkLen = 32;
    final blockCount = (dkLen + 31) ~/ 32;
    final derived = Uint8List(dkLen);
    var offset = 0;
    for (var blockIndex = 1; blockIndex <= blockCount; blockIndex++) {
      final blockSalt = Uint8List(salt.length + 4)
        ..setRange(0, salt.length, salt)
        ..[salt.length] = (blockIndex >> 24) & 0xff
        ..[salt.length + 1] = (blockIndex >> 16) & 0xff
        ..[salt.length + 2] = (blockIndex >> 8) & 0xff
        ..[salt.length + 3] = blockIndex & 0xff;
      var u = hmac.convert(blockSalt).bytes;
      final t = Uint8List.fromList(u);
      for (var i = 1; i < iterations; i++) {
        u = hmac.convert(u).bytes;
        for (var j = 0; j < t.length; j++) {
          t[j] ^= u[j];
        }
      }
      final take = math.min(t.length, dkLen - offset);
      derived.setRange(offset, offset + take, t);
      offset += take;
    }
    return derived;
  }

  static Variable<Object> _var(Object? value) {
    if (value is int) return Variable.withInt(value);
    if (value is double) return Variable.withReal(value);
    return Variable.withString(value?.toString() ?? '');
  }

  @visibleForTesting
  static String encryptPayload(
    Map<String, dynamic> payload,
    String base64Key,
  ) {
    final iv = encrypt.IV.fromSecureRandom(12);
    final encrypter = encrypt.Encrypter(
      encrypt.AES(encrypt.Key.fromBase64(base64Key), mode: encrypt.AESMode.gcm),
    );
    final encrypted = encrypter.encrypt(jsonEncode(payload), iv: iv);
    return jsonEncode({
      'format': 'finsight-encrypted-backup-v1',
      'iv': iv.base64,
      'ciphertext': encrypted.base64,
    });
  }

  @visibleForTesting
  static Map<String, dynamic> decryptPayload(
    String envelopeJson,
    String base64Key,
  ) {
    if (envelopeJson.length > 20 * 1024 * 1024) {
      throw const FormatException('Backup file is too large.');
    }
    final dynamic parsed;
    try {
      parsed = jsonDecode(envelopeJson);
    } catch (_) {
      throw const FormatException('Backup file is not valid JSON.');
    }
    if (parsed is! Map || parsed['format'] != 'finsight-encrypted-backup-v1') {
      throw const FormatException('Invalid FinSight backup format.');
    }
    final rawIv = parsed['iv'];
    final rawCiphertext = parsed['ciphertext'];
    if (rawIv is! String ||
        rawCiphertext is! String ||
        rawIv.isEmpty ||
        rawCiphertext.isEmpty) {
      throw const FormatException('Malformed backup envelope.');
    }
    try {
      final iv = encrypt.IV.fromBase64(rawIv);
      if (iv.bytes.length != 12) {
        throw const FormatException('Invalid backup IV length.');
      }
      final encrypter = encrypt.Encrypter(
        encrypt.AES(encrypt.Key.fromBase64(base64Key), mode: encrypt.AESMode.gcm),
      );
      final decrypted = encrypter.decrypt(
        encrypt.Encrypted.fromBase64(rawCiphertext),
        iv: iv,
      );
      final decoded = jsonDecode(decrypted);
      if (decoded is! Map || decoded['tables'] is! Map) {
        throw const FormatException('Invalid backup payload structure.');
      }
      return Map<String, dynamic>.from(decoded);
    } on FormatException {
      rethrow;
    } catch (_) {
      throw const FormatException(
        'Backup could not be decrypted or failed integrity verification.',
      );
    }
  }

  @visibleForTesting
  static Future<List<Map<String, dynamic>>> readAllowedTableRows(
    AppDatabase database,
    String table,
  ) => _rows(database, table);

  static Future<String> _loadOrCreateKey() async {
    final existing = await _storage.read(key: _keyName);
    if (existing != null && existing.isNotEmpty) return existing;
    final key = encrypt.Key.fromSecureRandom(32).base64;
    await _storage.write(key: _keyName, value: key);
    return key;
  }

  static Future<List<Map<String, dynamic>>> _rows(
    AppDatabase database,
    String table,
  ) async {
    if (!_allowedTables.contains(table)) {
      throw ArgumentError.value(table, 'table', 'Unsupported backup table');
    }
    final rows = await database.customSelect('SELECT * FROM $table').get();
    return rows.map((row) {
      final output = <String, dynamic>{};
      for (final entry in row.data.entries) {
        output[entry.key] = _jsonValue(entry.value);
      }
      return output;
    }).toList();
  }

  static Object? _jsonValue(Object? value) {
    if (value is DateTime) return value.toUtc().toIso8601String();
    if (value is List<int>) return base64Encode(value);
    return value;
  }
}

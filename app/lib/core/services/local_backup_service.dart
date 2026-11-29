import 'dart:convert';
import 'dart:io';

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
  };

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

  @visibleForTesting
  static Future<Map<String, dynamic>> buildBackupPayload(
    AppDatabase database,
  ) async {
    return {
      'version': 2,
      'created_at': DateTime.now().toUtc().toIso8601String(),
      'tables': {
        for (final table in _allowedTables) table: await _rows(database, table),
      },
    };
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

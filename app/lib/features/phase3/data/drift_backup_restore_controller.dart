import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../core/services/finance_data_service.dart';
import '../../../core/services/local_backup_service.dart';
import '../../../core/services/profile_service.dart';
import '../../../services/categories/category_registry.dart';
import '../../sms/data/database.dart';
import '../backup/backup_restore_contracts.dart';
import '../core/phase3_formatters.dart';
import 'phase3_cashflow_engine.dart';
import 'phase3_native_channel.dart';

/// SQLite + PBKDF2 AES-256-GCM encrypted backup/restore controller.
class DriftBackupRestoreController implements BackupRestoreController {
  final AppDatabase _db;
  final Phase3AppStateStore _stateStore;
  final Phase3NativeBridge _nativeBridge;
  final Future<void> Function(String path, String contents)? _shareFileCallback;
  final Future<String?> Function()? _backupTextLoader;
  final Future<Directory> Function()? _backupDirectoryProvider;
  final Future<void> Function()? _categoryReloader;
  final Clock _clock;

  DriftBackupRestoreController({
    AppDatabase? database,
    Phase3NativeBridge? nativeBridge,
    Future<void> Function(String path, String contents)? shareFileCallback,
    Future<String?> Function()? backupTextLoader,
    Future<Directory> Function()? backupDirectoryProvider,
    Future<void> Function()? categoryReloader,
    Clock clock = DateTime.now,
  }) : _db = database ?? AppDatabase.instance,
       _nativeBridge = nativeBridge ?? MethodChannelPhase3NativeBridge.instance,
       _shareFileCallback = shareFileCallback,
       _backupTextLoader = backupTextLoader,
       _backupDirectoryProvider = backupDirectoryProvider,
       _categoryReloader = categoryReloader,
       _clock = clock,
       _stateStore = Phase3AppStateStore(
         database ?? AppDatabase.instance,
         clock: clock,
       );

  @override
  Future<BackupMetadataSnapshot> loadMetadata({String? statusMessage}) async {
    final txCountRow = await _db
        .customSelect('SELECT COUNT(*) AS cnt FROM transactions')
        .getSingle();
    final catCountRow = await _db
        .customSelect('SELECT COUNT(*) AS cnt FROM custom_categories')
        .getSingle();
    final ruleCountRow = await _db
        .customSelect('SELECT COUNT(*) AS cnt FROM merchant_rules')
        .getSingle();

    final lastAtMs = await _stateStore.getInt(Phase3AppStateKeys.backupLastAt);
    final lastSize =
        await _stateStore.getInt(Phase3AppStateKeys.backupLastSizeBytes);
    final splitwiseConnected =
        (await _stateStore.getString(Phase3AppStateKeys.splitwiseConnected)) ==
            'true';

    return BackupMetadataSnapshot(
      lastBackupAt: lastAtMs == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastAtMs, isUtc: true)
              .toLocal(),
      lastBackupSizeBytes: lastSize,
      transactionCount: txCountRow.read<int>('cnt'),
      categoryCount: catCountRow.read<int>('cnt'),
      ruleCount: ruleCountRow.read<int>('cnt'),
      splitwiseConnected: splitwiseConnected,
      statusMessage: statusMessage,
    );
  }

  @override
  Future<String> exportCsvStatement() async {
    await ProfileService.exportData(
      scope: ExportScope.all,
      range: ExportRange.allTime,
      format: ExportFormat.csv,
    );
    return 'CSV statement exported cleanly.';
  }

  @override
  Future<BackupMetadataSnapshot> exportEncryptedBackup({
    required String passphrase,
  }) async {
    if (passphrase.trim().length < 8) {
      throw ArgumentError('Passphrase must be at least 8 characters.');
    }

    final payload = await LocalBackupService.buildBackupPayload(_db);
    final envelope = LocalBackupService.encryptPayloadWithPassphrase(
      payload,
      passphrase,
    );
    final bytesCount = utf8.encode(envelope).length;

    final dir = await _resolveBackupDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final now = _clock();
    final fileName =
        'finsight-backup-${now.toUtc().millisecondsSinceEpoch}.finsight';
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsString(envelope, flush: true);

    if (_shareFileCallback != null) {
      await _shareFileCallback(file.path, envelope);
    } else {
      try {
        await Share.shareXFiles(
          <XFile>[XFile(file.path)],
          subject: 'FinSight encrypted backup',
        );
      } catch (_) {
        // File stays safely saved inside app documents backup directory.
      }
    }

    await _stateStore.setInt(
      Phase3AppStateKeys.backupLastAt,
      now.toUtc().millisecondsSinceEpoch,
    );
    await _stateStore.setInt(
      Phase3AppStateKeys.backupLastSizeBytes,
      bytesCount,
    );

    return loadMetadata(
      statusMessage: 'Encrypted backup exported cleanly.',
    );
  }

  @override
  Future<BackupMetadataSnapshot> restoreFromBackup({
    required String passphrase,
    required RestoreMode mode,
  }) async {
    if (passphrase.trim().length < 8) {
      throw ArgumentError('Passphrase must be at least 8 characters.');
    }

    String? envelopeJson;
    if (_backupTextLoader != null) {
      envelopeJson = await _backupTextLoader();
    } else {
      envelopeJson = await _nativeBridge.pickBackupFile();
      envelopeJson ??= await _readLatestLocalBackup();
    }

    if (envelopeJson == null || envelopeJson.trim().isEmpty) {
      throw StateError(
        'No backup file selected or saved locally yet.',
      );
    }

    final payload = LocalBackupService.decryptPayloadWithPassphrase(
      envelopeJson,
      passphrase,
    );

    await LocalBackupService.restoreFromPayload(
      _db,
      payload,
      replace: mode == RestoreMode.replace,
    );

    if (_categoryReloader != null) {
      await _categoryReloader();
    } else {
      try {
        await CategoryRegistry.instance.load();
      } catch (_) {}
    }

    FinanceDataService.changes.value++;
    return loadMetadata(
      statusMessage: mode == RestoreMode.replace
          ? 'Backup restored and local data replaced.'
          : 'Backup merged cleanly with existing data.',
    );
  }

  Future<Directory> _resolveBackupDirectory() async {
    if (_backupDirectoryProvider != null) {
      return _backupDirectoryProvider();
    }
    final docs = await getApplicationDocumentsDirectory();
    return Directory('${docs.path}${Platform.pathSeparator}backups');
  }

  Future<String?> _readLatestLocalBackup() async {
    try {
      final dir = await _resolveBackupDirectory();
      if (!await dir.exists()) return null;
      final files = await dir
          .list()
          .where((e) => e is File && e.path.endsWith('.finsight'))
          .cast<File>()
          .toList();
      if (files.isEmpty) return null;
      files.sort(
        (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
      );
      return await files.first.readAsString();
    } catch (_) {
      return null;
    }
  }
}

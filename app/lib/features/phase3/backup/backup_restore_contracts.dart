import '../../../core/services/local_backup_service.dart';
import '../../../core/services/profile_service.dart';

/// Backup passphrase strength classification (`BR-4`).
enum BackupPassphraseStrength { weak, fair, strong }

/// Strategy when restoring an encrypted local backup (`BR-5`).
enum RestoreMode { merge, replace }

/// Summary metadata rendered on [BackupRestoreScreen] (`BR-1`).
class BackupMetadataSnapshot {
  final DateTime? lastBackupAt;
  final int? lastBackupSizeBytes;
  final int transactionCount;
  final int categoryCount;
  final int ruleCount;
  final bool splitwiseConnected;
  final bool isOffline;
  final String? statusMessage;

  const BackupMetadataSnapshot({
    this.lastBackupAt,
    this.lastBackupSizeBytes,
    this.transactionCount = 0,
    this.categoryCount = 0,
    this.ruleCount = 0,
    this.splitwiseConnected = false,
    this.isOffline = false,
    this.statusMessage,
  });
}

/// Evaluates passphrase strength consistently without external dependencies.
BackupPassphraseStrength evaluatePassphraseStrength(String passphrase) {
  final trimmed = passphrase.trim();
  if (trimmed.length < 8) return BackupPassphraseStrength.weak;
  final hasUpper = RegExp(r'[A-Z]').hasMatch(trimmed);
  final hasLower = RegExp(r'[a-z]').hasMatch(trimmed);
  final hasDigit = RegExp(r'[0-9]').hasMatch(trimmed);
  final hasSymbol = RegExp(r'[^A-Za-z0-9]').hasMatch(trimmed);
  final score = [hasUpper, hasLower, hasDigit, hasSymbol].where((b) => b).length;
  if (trimmed.length >= 12 && score >= 3) {
    return BackupPassphraseStrength.strong;
  }
  if (score >= 2) {
    return BackupPassphraseStrength.fair;
  }
  return BackupPassphraseStrength.weak;
}

/// Contract binding Backup & Restore UI to `LocalBackupService` + `ProfileService` (`BLOCKED-P3-7`).
abstract class BackupRestoreController {
  Future<BackupMetadataSnapshot> loadMetadata();
  Future<String> exportCsvStatement();
  Future<BackupMetadataSnapshot> exportEncryptedBackup({
    required String passphrase,
  });
  Future<BackupMetadataSnapshot> restoreFromBackup({
    required String passphrase,
    required RestoreMode mode,
  });
}

/// Production adapter wrapping [LocalBackupService] and [ProfileService].
class DefaultBackupRestoreController implements BackupRestoreController {
  @override
  Future<BackupMetadataSnapshot> loadMetadata() async {
    return const BackupMetadataSnapshot();
  }

  @override
  Future<String> exportCsvStatement() async {
    await ProfileService.exportData(
      scope: ExportScope.all,
      range: ExportRange.allTime,
      format: ExportFormat.csv,
    );
    return 'CSV statement exported';
  }

  @override
  Future<BackupMetadataSnapshot> exportEncryptedBackup({
    required String passphrase,
  }) async {
    if (passphrase.trim().length < 8) {
      throw ArgumentError('Passphrase must be at least 8 characters.');
    }
    await LocalBackupService.shareEncryptedBackup();
    return BackupMetadataSnapshot(
      lastBackupAt: DateTime.now(),
      statusMessage: 'Encrypted backup shared cleanly.',
    );
  }

  @override
  Future<BackupMetadataSnapshot> restoreFromBackup({
    required String passphrase,
    required RestoreMode mode,
  }) async {
    // Atomic PBKDF2 encrypted restore handler belongs to backend (`BLOCKED-P3-7`).
    throw UnsupportedError(
      'Passphrase backup restore requires backend atomic DB importer.',
    );
  }
}

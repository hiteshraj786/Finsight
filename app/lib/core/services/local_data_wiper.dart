import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/sms/data/database.dart';
import 'pin_service.dart';

/// Wipes all user-specific local financial records, caches, and encryption keys
/// when signing out or resetting the local security PIN.
class LocalDataWiper {
  LocalDataWiper._();

  static const _backupKeyName = 'finsight_local_backup_key_v1';
  static const _splitwiseApiTokenKey = 'finsight_splitwise_api_token_v1';
  static const _ownerUserIdKey = 'finsight_local_owner_user_id';
  static const _secureKeyPrefixes = [
    'finsight_finance_accounts_',
    'finsight_profile_preferences_',
    'finsight_profile_display_name_',
  ];

  static Future<void> recordOwner(String userId) async {
    final clean = userId.trim();
    if (clean.isEmpty) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_ownerUserIdKey, clean);
  }

  /// Preserves local data when the same user logs back in, and wipes all local
  /// records & caches when a different user logs into this device.
  static Future<bool> wipeIfDifferentUser(
    String currentUserId, {
    AppDatabase? database,
    bool wipeSecureKey = true,
  }) async {
    final clean = currentUserId.trim();
    if (clean.isEmpty) return false;
    final prefs = await SharedPreferences.getInstance();
    final previous = prefs.getString(_ownerUserIdKey);
    if (previous != null && previous.isNotEmpty && previous != clean) {
      await wipeAll(database: database, wipeSecureKey: wipeSecureKey);
      final updatedPrefs = await SharedPreferences.getInstance();
      await updatedPrefs.setString(_ownerUserIdKey, clean);
      return true;
    }
    await prefs.setString(_ownerUserIdKey, clean);
    return false;
  }

  static Future<void> wipeAll({
    AppDatabase? database,
    bool wipeSecureKey = true,
  }) async {
    PinService.lockSession();
    final db = database ?? AppDatabase.instance;

    await db.transaction(() async {
      await db.delete(db.transactions).go();
      await db.delete(db.merchantRules).go();
      await db.delete(db.appStates).go();
      await db.delete(db.customCategories).go();
      await db.customStatement('DELETE FROM budgets');
      await db.customStatement('DELETE FROM recurring_patterns');
      await db.customStatement('DELETE FROM savings_goals');
      await db.customStatement('DELETE FROM insights');
      await db.customStatement('DELETE FROM unusual_flags');
      await db.customStatement('DELETE FROM scheduled_outflows');
      await db.customStatement('DELETE FROM wishlist_items');
      await db.customStatement('DELETE FROM splitwise_groups');
      await db.customStatement('DELETE FROM splitwise_friends');
      await db.customStatement('DELETE FROM splitwise_expenses');
      await db.customStatement('DELETE FROM splitwise_settlements');
    });
    await db.seedBuiltInCategories();

    final prefs = await SharedPreferences.getInstance();
    for (final key in prefs.getKeys().toList()) {
      if (_secureKeyPrefixes.any(key.startsWith) ||
          key == 'auth_google_oauth_pending' ||
          key == _ownerUserIdKey) {
        await prefs.remove(key);
      }
    }

    if (wipeSecureKey) {
      try {
        const storage = FlutterSecureStorage();
        await storage.delete(key: _backupKeyName);
        await storage.delete(key: _splitwiseApiTokenKey);
      } catch (_) {
        // Ignore platform channel unavailability in headless test environments.
      }
    }
  }
}

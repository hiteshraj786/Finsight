import '../../sms/data/database.dart';
import '../affordability/affordability_contracts.dart';
import '../backup/backup_restore_contracts.dart';
import '../forecast/forecast_contracts.dart';
import '../splitwise/splitwise_contracts.dart';
import 'drift_affordability_repository.dart';
import 'drift_backup_restore_controller.dart';
import 'drift_forecast_repository.dart';
import 'drift_splitwise_repository.dart';

/// Central provider supplying live SQLite-backed Phase 3 repositories & controllers.
class Phase3RepositoryProvider {
  Phase3RepositoryProvider._();

  static ForecastRepository? _forecastOverride;
  static AffordabilityRepository? _affordabilityOverride;
  static WishlistRepository? _wishlistOverride;
  static SplitwiseRepository? _splitwiseOverride;
  static SplitwiseDedupRepository? _splitwiseDedupOverride;
  static SplitwiseAuthController? _splitwiseAuthOverride;
  static SettlementController? _settlementOverride;
  static BackupRestoreController? _backupOverride;

  static ForecastRepository get forecast =>
      _forecastOverride ?? _defaultForecast;
  static final ForecastRepository _defaultForecast =
      DriftForecastRepository(database: AppDatabase.instance);

  static AffordabilityRepository get affordability =>
      _affordabilityOverride ?? _defaultAffordability;
  static final AffordabilityRepository _defaultAffordability =
      DriftAffordabilityRepository(database: AppDatabase.instance);

  static WishlistRepository get wishlist =>
      _wishlistOverride ?? _defaultWishlist;
  static final WishlistRepository _defaultWishlist =
      DriftWishlistRepository(database: AppDatabase.instance);

  static DriftSplitwiseRepository get _defaultSplitwise =>
      _cachedDefaultSplitwise ??= DriftSplitwiseRepository(
        database: AppDatabase.instance,
      );
  static DriftSplitwiseRepository? _cachedDefaultSplitwise;

  static SplitwiseRepository get splitwise =>
      _splitwiseOverride ?? _defaultSplitwise;

  static SplitwiseDedupRepository get splitwiseDedup =>
      _splitwiseDedupOverride ?? _defaultSplitwise;

  static SplitwiseAuthController get splitwiseAuth =>
      _splitwiseAuthOverride ?? _defaultSplitwiseAuth;
  static final SplitwiseAuthController _defaultSplitwiseAuth =
      LiveSplitwiseAuthController(repository: _defaultSplitwise);

  static SettlementController get settlement =>
      _settlementOverride ?? _defaultSettlement;
  static final SettlementController _defaultSettlement =
      DriftSettlementController(database: AppDatabase.instance);

  static BackupRestoreController get backupRestore =>
      _backupOverride ?? _defaultBackup;
  static final BackupRestoreController _defaultBackup =
      DriftBackupRestoreController(database: AppDatabase.instance);

  static void resetOverrides() {
    _forecastOverride = null;
    _affordabilityOverride = null;
    _wishlistOverride = null;
    _splitwiseOverride = null;
    _splitwiseDedupOverride = null;
    _splitwiseAuthOverride = null;
    _settlementOverride = null;
    _backupOverride = null;
  }
}

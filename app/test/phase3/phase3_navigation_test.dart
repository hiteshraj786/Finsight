import 'package:finsight/core/constants/app_routes.dart';
import 'package:finsight/core/widgets/auth_guard.dart';
import 'package:finsight/features/categories/manage_categories_screen.dart';
import 'package:finsight/features/phase3/affordability/affordability_check_screen.dart';
import 'package:finsight/features/phase3/backup/backup_restore_screen.dart';
import 'package:finsight/features/phase3/core/phase3_deep_links.dart';
import 'package:finsight/features/phase3/forecast/add_scheduled_outflow_screen.dart';
import 'package:finsight/features/phase3/forecast/upcoming_forecast_screen.dart';
import 'package:finsight/features/phase3/splitwise/connect_splitwise_screen.dart';
import 'package:finsight/features/phase3/splitwise/settle_up_balance_screen.dart';
import 'package:finsight/features/phase3/splitwise/split_sms_expense_screen.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_group_detail_screen.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_hub_screen.dart';
import 'package:finsight/features/phase3/splitwise/splitwise_settings_screen.dart';
import 'package:finsight/features/phase3/wishlist/add_wishlist_item_screen.dart';
import 'package:finsight/features/phase3/wishlist/wishlist_screen.dart';
import 'package:finsight/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Phase3DeepLinks.parse', () {
    test('parses all notification deep-link payloads cleanly', () {
      final wish = Phase3DeepLinks.parse('wishlist_ready:item_42');
      expect(wish?.routeName, AppRoutes.phase3Affordability);
      expect(wish?.arguments, 'item_42');

      final outflow = Phase3DeepLinks.parse('outflow_due:rent_nov');
      expect(outflow?.routeName, AppRoutes.phase3Forecast);
      expect(outflow?.arguments, 'rent_nov');

      final settle = Phase3DeepLinks.parse('splitwise_settle:rahul_1');
      expect(settle?.routeName, AppRoutes.phase3SettleUp);
      expect(settle?.arguments, 'rahul_1');
    });

    test('parses URI query parameter deep links cleanly', () {
      final wish = Phase3DeepLinks.parse('/phase3/affordability?itemId=w9');
      expect(wish?.routeName, AppRoutes.phase3Affordability);
      expect(wish?.arguments, 'w9');

      final outflow = Phase3DeepLinks.parse('/phase3/forecast?outflowId=o7');
      expect(outflow?.routeName, AppRoutes.phase3Forecast);
      expect(outflow?.arguments, 'o7');

      final settle = Phase3DeepLinks.parse(
        '/phase3/splitwise/settle?counterpartyId=f3',
      );
      expect(settle?.routeName, AppRoutes.phase3SettleUp);
      expect(settle?.arguments, 'f3');

      expect(Phase3DeepLinks.parse(''), isNull);
      expect(Phase3DeepLinks.parse('/home'), isNull);
    });
  });

  group('FinSightApp.generateRoute Phase 3 resolution', () {
    Widget buildChild(RouteSettings settings) {
      final route = FinSightApp.generateRoute(settings) as MaterialPageRoute<dynamic>;
      return _FakeBuildContextRunner(builder: route.builder).buildWidget();
    }

    test('resolves all Phase 3 named routes and deep links behind AuthGuard', () {
      final cases = <(String name, Object? args, Type expectedChildType)>[
        (AppRoutes.phase3Forecast, null, UpcomingForecastScreen),
        ('outflow_due:rent_1', null, UpcomingForecastScreen),
        (AppRoutes.phase3AddOutflow, null, AddScheduledOutflowScreen),
        (AppRoutes.phase3Affordability, null, AffordabilityCheckScreen),
        ('wishlist_ready:sony_1', null, AffordabilityCheckScreen),
        (AppRoutes.phase3Wishlist, null, WishlistScreen),
        (AppRoutes.phase3AddWishlist, null, AddWishlistItemScreen),
        (AppRoutes.phase3Splitwise, 2, SplitwiseHubScreen),
        (AppRoutes.phase3SplitwiseConnect, null, ConnectSplitwiseScreen),
        (AppRoutes.phase3SplitwiseSettings, null, SplitwiseSettingsScreen),
        (AppRoutes.phase3SplitwiseGroup, 'flat_402', SplitwiseGroupDetailScreen),
        (AppRoutes.phase3SplitSms, null, SplitSmsExpenseScreen),
        (AppRoutes.phase3SettleUp, null, SettleUpBalanceScreen),
        ('splitwise_settle:rahul', null, SettleUpBalanceScreen),
        (AppRoutes.categories, null, ManageCategoriesScreen),
        (AppRoutes.exportData, null, BackupRestoreScreen),
        (AppRoutes.backupRestore, null, BackupRestoreScreen),
      ];

      for (final c in cases) {
        final widget = buildChild(RouteSettings(name: c.$1, arguments: c.$2));
        expect(widget, isA<AuthGuard>(), reason: 'Route ${c.$1} uses AuthGuard');
        final child = (widget as AuthGuard).child;
        expect(
          child.runtimeType,
          c.$3,
          reason: 'Route ${c.$1} should resolve to ${c.$3}',
        );
      }
    });
  });
}

class _FakeBuildContextRunner extends StatelessWidget {
  final WidgetBuilder builder;
  const _FakeBuildContextRunner({required this.builder});

  Widget buildWidget() => builder(_DummyElement(this));

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _DummyElement extends StatelessElement {
  _DummyElement(super.widget);
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';

import '../../core/services/language_service.dart';
import '../../core/services/currency_service.dart';
import '../../core/theme/app_colors.dart';
import '../home/home_screen.dart';
import '../profile/profile_screens.dart';

import '../sms/data/transaction_repository.dart';
import '../sms/models/parsed_transaction.dart';
import '../sms/models/transaction_status.dart';
import '../sms/presentation/screens/manual_add_sheet.dart';
import '../sms/presentation/screens/new_transaction_popup_sheet.dart';
import '../sms/presentation/screens/sms_shell_screen.dart';
import '../sms/presentation/screens/transaction_detail_sheet.dart';
import '../sms/presentation/screens/transactions_screen.dart';
import '../sms/services/sms_sync_service.dart';
import '../sms/services/payment_notification_service.dart';
import '../sms/services/payment_popup.dart';
import '../insights/presentation/screens/insights_home_screen.dart';

/// Activity tab screen dedicated to SMS transactions review, scanning, and sync.
class ActivityScreen extends StatefulWidget {
  const ActivityScreen({super.key});

  @override
  State<ActivityScreen> createState() => _ActivityScreenState();
}

class _ActivityScreenState extends State<ActivityScreen> {
  final SmsSyncService _syncService = SmsSyncService.instance;
  late final TransactionRepository _repository = _syncService.repository;

  @override
  void initState() {
    super.initState();
    unawaited(_syncService.attach());
  }

  @override
  void dispose() {
    _syncService.detach();
    super.dispose();
  }

  void _openSms({bool startImport = false}) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SmsShellScreen(
          repository: _repository,
          startImport: startImport,
        ),
      ),
    );
  }

  void _openManualAdd() {
    ManualAddSheet.show(
      context,
      repository: _repository,
      onSaved: () => setState(() {}),
    );
  }

  /// This month's transactions with the filter bar. Import, review and
  /// manual add live in the top-right menu.
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TransactionsScreen(
      repository: _repository,
      onAddManual: _openManualAdd,
      title: 'Activity'.tr(),
      actions: [
        PopupMenuButton<VoidCallback>(
          tooltip: 'More',
          icon: Icon(Icons.more_vert_rounded, color: scheme.onSurface),
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            PopupMenuItem(
              value: () => _openSms(startImport: true),
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.sync_rounded),
                title: Text('Import SMS'.tr()),
                subtitle: Text('Choose how far back'.tr()),
              ),
            ),
            PopupMenuItem(
              value: _openSms,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.fact_check_outlined),
                title: Text('Review SMS'.tr()),
                subtitle: Text('Confirm imported transactions'.tr()),
              ),
            ),
            PopupMenuItem(
              value: _openManualAdd,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.edit_note_rounded),
                title: Text('Add Manual'.tr()),
                subtitle: Text('Record an expense'.tr()),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

typedef InsightsScreen = InsightsHomeScreen;
typedef BudgetScreen = InsightsHomeScreen;

/// The unified app shell that wraps all four main tabs with a single,
/// shared bottom navigation bar. This ensures consistent navigation
/// from any tab and instant language / currency reactivity everywhere.
class MainShellScreen extends StatefulWidget {
  /// Optional initial tab index (0=Home, 1=Activity, 2=Insights, 3=Profile).
  final int initialTab;
  const MainShellScreen({super.key, this.initialTab = 0});

  @override
  State<MainShellScreen> createState() => _MainShellScreenState();
}

class _MainShellScreenState extends State<MainShellScreen> {
  late int _currentIndex;
  final SmsSyncService _syncService = SmsSyncService.instance;
  late final Stream<List<ParsedTransaction>> _pendingStream = _syncService
      .repository
      .watchAll(statusFilter: TransactionStatus.pending);
  bool _popupModalOpen = false;

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialTab;
    unawaited(_syncService.attach());
    unawaited(PaymentNotificationService.instance.attach());
    _syncService.popups.addListener(_onPopupQueueChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _showQueuedPopup();
      _maybeOfferPaymentPopups();
    });
  }

  @override
  void dispose() {
    _syncService.popups.removeListener(_onPopupQueueChanged);
    PaymentNotificationService.instance.detach();
    _syncService.detach();
    super.dispose();
  }

  void _onPopupQueueChanged() {
    if (!mounted || _popupModalOpen) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _showQueuedPopup());
  }

  void _showQueuedPopup() {
    if (!mounted ||
        _popupModalOpen ||
        !_syncService.popups.isShowing ||
        _syncService.popups.currentPopup == null) {
      return;
    }

    final tx = _syncService.popups.currentPopup!;
    _popupModalOpen = true;
    NewTransactionPopupSheet.show(
      context,
      transaction: tx,
      onConfirm: (category) async {
        if (tx.id != null) {
          await _syncService.repository.updatePartyAndCategory(
            tx.id!,
            category: category,
            applyToPast: true,
          );
          await _syncService.repository.updateStatus(
            tx.id!,
            TransactionStatus.confirmed,
          );
        }
        _syncService.popups.markDismissed();
      },
      onIgnore: () async {
        if (tx.id != null) {
          await _syncService.repository.updateStatus(
            tx.id!,
            TransactionStatus.ignored,
          );
        }
        _syncService.popups.markDismissed();
      },
      onEdit: () {
        _syncService.popups.markDismissed();
        TransactionDetailSheet.show(
          context,
          transaction: tx,
          repository: _syncService.repository,
          onSaved: () {},
        );
      },
    ).whenComplete(() {
      _popupModalOpen = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _showQueuedPopup());
    });
  }

  Future<void> _maybeOfferPaymentPopups() async {
    if (!await Permission.sms.isGranted) return;
    if (!await PaymentPopup.isEnabled() || await PaymentPopup.hasPermission()) {
      return;
    }
    if (!await PaymentPopup.takePromptTurn() || !mounted) return;
    final allow = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: const Icon(Icons.picture_in_picture_alt_rounded),
        title: const Text('Show payment popups?'),
        content: const Text(
          'After a bank SMS arrives, FinSight can show a small card over GPay '
          'or another app after five seconds so you can categorise it.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Not now'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Allow'),
          ),
        ],
      ),
    );
    if (allow == true) await PaymentPopup.requestPermission();
  }

  @override
  Widget build(BuildContext context) {
    // React to language + currency changes so the bottom bar labels update.
    return ValueListenableBuilder<String>(
      valueListenable: LanguageService.selectedLanguage,
      builder: (context, _, child) => ValueListenableBuilder<String>(
        valueListenable: CurrencyService.selected,
        builder: (context, _, child2) {
          final scheme = Theme.of(context).colorScheme;
          return Scaffold(
            body: IndexedStack(
              key: ValueKey(
                'shell_stack_${LanguageService.current}_${CurrencyService.current}',
              ),
              index: _currentIndex,
              children: [
                HomeScreen(
                  onOpenTab: (index) => setState(() => _currentIndex = index),
                ),
                const ActivityScreen(),
                const InsightsScreen(),
                const ProfileScreen(),
              ],
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: Container(
                height: 76,
                decoration: BoxDecoration(
                  color: scheme.surface,
                  border: Border(top: BorderSide(color: scheme.outlineVariant)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _navItem(
                      0,
                      Icons.account_balance_wallet_outlined,
                      'Home'.tr(),
                      scheme,
                    ),
                    StreamBuilder<List<ParsedTransaction>>(
                      stream: _pendingStream,
                      builder: (context, snapshot) => _navItem(
                        1,
                        Icons.receipt_long_outlined,
                        'Activity'.tr(),
                        scheme,
                        badge: snapshot.data?.length ?? 0,
                      ),
                    ),
                    _navItem(
                      2,
                      Icons.query_stats_rounded,
                      'Insights'.tr(),
                      scheme,
                    ),
                    _navItem(
                      3,
                      Icons.person_outline_rounded,
                      'Profile'.tr(),
                      scheme,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _navItem(
    int index,
    IconData icon,
    String label,
    ColorScheme scheme, {
    int badge = 0,
  }) {
    final active = _currentIndex == index;
    return InkWell(
      onTap: () => setState(() => _currentIndex = index),
      child: SizedBox(
        width: 66,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Badge(
              isLabelVisible: badge > 0,
              label: Text(badge > 99 ? '99+' : '$badge'),
              backgroundColor: AppColors.warning,
              textColor: const Color(0xFF3A2A06),
              child: Icon(
                icon,
                color: active ? scheme.primary : scheme.onSurfaceVariant,
                size: 23,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 10.5,
                color: active ? scheme.primary : scheme.onSurfaceVariant,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

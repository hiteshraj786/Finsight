import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_overlay_window/flutter_overlay_window.dart';

import '../../core/theme/app_theme.dart' as core_theme;
import '../../features/sms/data/transaction_repository.dart';
import '../../features/sms/models/parsed_transaction.dart';
import '../../features/sms/models/payment_method.dart';
import '../../features/sms/models/transaction_status.dart';
import '../../features/sms/models/transaction_type.dart';
import '../../features/sms/services/payment_popup.dart';
import '../../features/sms/presentation/widgets/amount_text.dart';
import '../../features/sms/presentation/widgets/category_widgets.dart';
import '../../features/sms/presentation/widgets/masking_helpers.dart';
import '../../services/categories/category_registry.dart';

class PaymentOverlayApp extends StatelessWidget {
  const PaymentOverlayApp({super.key});

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<ThemeMode>(
    valueListenable: core_theme.AppTheme.themeMode,
    builder: (context, themeMode, _) => MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: core_theme.AppTheme.lightTheme,
      darkTheme: core_theme.AppTheme.darkTheme,
      themeMode: themeMode,
      home: const Material(color: Colors.transparent, child: PaymentOverlay()),
    ),
  );
}

class PaymentOverlay extends StatefulWidget {
  @visibleForTesting
  final ParsedTransaction? initialTransaction;

  @visibleForTesting
  final bool isPreview;

  const PaymentOverlay({
    super.key,
    this.initialTransaction,
    this.isPreview = false,
  });

  @override
  State<PaymentOverlay> createState() => _PaymentOverlayState();
}

class _PaymentOverlayState extends State<PaymentOverlay> {
  late final TransactionRepository _repository = TransactionRepository();
  StreamSubscription<dynamic>? _messages;
  ParsedTransaction? _transaction;
  String _category = 'Uncategorized';
  bool _saving = false;
  bool _isPreview = false;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _isPreview = widget.isPreview;
    if (widget.initialTransaction != null) {
      _transaction = widget.initialTransaction;
      _category = widget.initialTransaction!.category;
      return;
    }
    _messages = FlutterOverlayWindow.overlayListener.listen(
      (msg) => _load(message: msg),
    );
    _load();
  }

  @override
  void dispose() {
    _messages?.cancel();
    super.dispose();
  }

  ParsedTransaction _previewSample() => ParsedTransaction(
    id: -1,
    amountPaise: 100,
    type: TransactionType.credit,
    party: 'Saurabh Kumar',
    category: 'Uncategorized',
    paymentMethod: PaymentMethod.upi,
    date: DateTime.now(),
    status: TransactionStatus.pending,
  );

  Future<void> _load({dynamic message}) async {
    final gen = ++_loadGeneration;
    try {
      await FlutterOverlayWindow.resizeOverlay(
        WindowSize.matchParent,
        PaymentPopup.heightDp,
        false,
      );
    } catch (_) {}
    await CategoryRegistry.instance.load();

    dynamic reloadPayload;
    if (message is Map && message.containsKey('reload')) {
      reloadPayload = message['reload'];
    }
    reloadPayload ??= await _repository.getAppState(
      PaymentPopup.pendingTransactionKey,
    );

    if (!mounted || gen != _loadGeneration) return;

    if (reloadPayload == PaymentPopup.previewValue ||
        reloadPayload?.toString() == PaymentPopup.previewValue) {
      final sample = _previewSample();
      setState(() {
        _transaction = sample;
        _category = sample.category;
        _saving = false;
        _isPreview = true;
      });
      return;
    }

    final id = reloadPayload is int
        ? reloadPayload
        : int.tryParse(reloadPayload?.toString() ?? '');
    ParsedTransaction? transaction = id == null
        ? null
        : await _repository.findById(id);
    if (transaction == null && id != null) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      transaction = await _repository.findById(id);
    }
    if (!mounted || gen != _loadGeneration) return;
    if (transaction == null) {
      await _close();
      return;
    }
    setState(() {
      _transaction = transaction;
      _category = transaction!.category;
      _saving = false;
      _isPreview = false;
    });
  }

  Future<void> _close() async {
    try {
      await FlutterOverlayWindow.closeOverlay();
    } catch (_) {}
  }

  Future<void> _finish(TransactionStatus status) async {
    if (_isPreview) {
      await _close();
      return;
    }
    final transaction = _transaction;
    if (transaction?.id == null || _saving) return;
    setState(() => _saving = true);
    if (status == TransactionStatus.confirmed &&
        _category != transaction!.category) {
      await _repository.updatePartyAndCategory(
        transaction.id!,
        category: _category,
        applyToPast: true,
      );
    }
    await _repository.updateStatus(transaction!.id!, status);
    await _close();
  }

  @override
  Widget build(BuildContext context) {
    final transaction = _transaction;
    if (transaction == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    final isCredit = transaction.type.name == 'credit';
    final details = [
      if (transaction.paymentMethod.name != 'unknown')
        transaction.paymentMethod.label,
      if (transaction.accountLast4 != null)
        maskAccount(transaction.accountLast4),
      if (_isPreview) 'Preview',
    ].join(' · ');
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.15,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
        child: Card(
          elevation: 10,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(14, 10, 10, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${transaction.party} · '
                            '${isCredit ? 'received' : 'paid'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          AmountText(
                            amountPaise: transaction.amountPaise,
                            type: transaction.type,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                          const SizedBox(height: 3),
                          Text(
                            details.isEmpty ? 'Bank transaction' : details,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _close,
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.close,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (final category in CategoryRegistry.instance.names)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: CategoryChip(
                            category: category,
                            isSelected: category == _category,
                            showIcon: true,
                            onTap: () => setState(() => _category = category),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      TextButton(
                        style: TextButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        ),
                        onPressed: _saving
                            ? null
                            : () => _finish(TransactionStatus.ignored),
                        child: const Text('Ignore'),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            style: TextButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _saving ? null : _close,
                            child: const Text('Later'),
                          ),
                          const SizedBox(width: 6),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 8,
                              ),
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: _saving
                                ? null
                                : () => _finish(TransactionStatus.confirmed),
                            child: const Text('Confirm'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

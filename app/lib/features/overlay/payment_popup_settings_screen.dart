import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../features/sms/data/transaction_repository.dart';
import '../../features/sms/services/payment_notification_service.dart';
import '../../features/sms/services/payment_popup.dart';

/// Settings -> Payment popups: turn the over-other-apps popup and Android
/// UPI app notification detection on or off, inspect live service diagnostics,
/// and test the overlay popup.
class PaymentPopupSettingsScreen extends StatefulWidget {
  const PaymentPopupSettingsScreen({super.key});

  @override
  State<PaymentPopupSettingsScreen> createState() =>
      _PaymentPopupSettingsScreenState();
}

class _PaymentPopupSettingsScreenState extends State<PaymentPopupSettingsScreen>
    with WidgetsBindingObserver {
  bool _enabled = true;
  bool _permission = false;
  bool _notifEnabled = true;
  bool _notifPermission = false;
  PaymentNotificationDiagnostics _diagnostics =
      const PaymentNotificationDiagnostics();
  bool _reconnecting = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from Android's permission pages.
    if (state == AppLifecycleState.resumed) _refresh();
  }

  Future<void> _refresh() async {
    final enabled = await PaymentPopup.isEnabled();
    final permission = await PaymentPopup.hasPermission();
    final notifEnabled = await PaymentNotificationService.isEnabled();
    final notifPermission = await PaymentNotificationService.hasPermission();
    final diagnostics = await PaymentNotificationService.getDiagnostics();
    if (!mounted) return;
    setState(() {
      _enabled = enabled;
      _permission = permission;
      _notifEnabled = notifEnabled;
      _notifPermission = notifPermission;
      _diagnostics = diagnostics;
      _loading = false;
    });
  }

  Future<void> _toggle(bool value) async {
    if (value && !_permission) {
      await PaymentPopup.requestPermission();
    }
    await PaymentPopup.setEnabled(value);
    await _refresh();
  }

  Future<void> _toggleNotif(bool value) async {
    if (value && !_notifPermission) {
      await PaymentNotificationService.openSettings();
    }
    await PaymentNotificationService.setEnabled(value);
    if (value) {
      await PaymentNotificationService.instance.attach();
    }
    await _refresh();
  }

  Future<void> _reconnectListener() async {
    setState(() => _reconnecting = true);
    await PaymentNotificationService.requestRebind();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    await _refresh();
    if (mounted) {
      setState(() => _reconnecting = false);
    }
  }

  Future<void> _tryIt() async {
    final repository = TransactionRepository();
    final transactions = await repository.getAll();
    final latest = transactions.isEmpty ? null : transactions.first;
    if (!mounted) return;
    _snack('Press Home or open GPay now — the popup appears in 5 seconds.');
    await Future<void>.delayed(PaymentPopup.delay);
    if (latest?.id != null) {
      await PaymentPopup.show(
        latest!.id!,
        repository,
        transaction: latest,
      );
    } else {
      await PaymentPopup.showPreview(repository);
    }
    if (mounted) await _refresh();
  }

  void _snack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  String _formatLastEvent() {
    final app = _diagnostics.lastEventApp;
    final time = _diagnostics.lastEventTime;
    if (app == null || time == null) return 'None yet';
    return '$app · ${DateFormat('d MMM, HH:mm').format(time)}';
  }

  String _formatOverlayOutcome() {
    final status = _diagnostics.lastOverlayStatus;
    if (status == null) return 'None yet';
    if (status == 'shown') return 'Shown';
    if (status == 'fallback_notif') return 'Shown as notification alert';
    if (status == 'permission_missing') return 'Blocked (overlay permission off)';
    if (status.startsWith('error:')) {
      return 'Failed (${status.substring(6)})';
    }
    return status;
  }

  String _formatParseStatus() {
    final status = _diagnostics.lastParseStatus;
    if (status == null) return 'None yet';
    if (status == 'parsed:debit') return 'Debit detected';
    if (status == 'parsed:credit') return 'Credit detected';
    if (status == 'duplicate') return 'Duplicate (already saved)';
    if (status.startsWith('skipped:')) {
      return 'Skipped (${status.substring(8)})';
    }
    return status;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = _enabled && _permission;
    final notifActive = _notifEnabled && _notifPermission;
    return Scaffold(
      appBar: AppBar(title: const Text('Payment popups')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Icon(
                  Icons.picture_in_picture_alt_rounded,
                  size: 56,
                  color: scheme.primary,
                ),
                const SizedBox(height: 14),
                Text(
                  'See each payment the moment you make it',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '5 seconds after a bank SMS or UPI app notification arrives, '
                  'a small card shows the amount, merchant and payment method '
                  'on top of GPay or PhonePe. Pick a category and confirm.',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    height: 1.45,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 22),
                Card(
                  elevation: 0,
                  color: scheme.surfaceContainerLow,
                  child: SwitchListTile(
                    value: active,
                    onChanged: _toggle,
                    activeThumbColor: scheme.primary,
                    title: const Text('Show popup over other apps'),
                    subtitle: Text(
                      _permission
                          ? 'Allowed by Android'
                          : 'Needs "Display over other apps" permission',
                    ),
                  ),
                ),
                if (!_permission) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: PaymentPopup.requestPermission,
                    icon: const Icon(Icons.open_in_new_rounded),
                    label: const Text('Open Display-over-apps settings'),
                  ),
                ],
                const SizedBox(height: 14),
                Card(
                  elevation: 0,
                  color: scheme.surfaceContainerLow,
                  child: SwitchListTile(
                    value: notifActive,
                    onChanged: _toggleNotif,
                    activeThumbColor: scheme.primary,
                    title: const Text('Detect UPI & bank app notifications'),
                    subtitle: Text(
                      _notifPermission
                          ? 'Listening to GPay, PhonePe, Paytm, BHIM, CRED & bank alerts'
                          : 'Works even when your bank does not send an SMS',
                    ),
                  ),
                ),
                if (!_notifPermission) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: PaymentNotificationService.openSettings,
                    icon: const Icon(Icons.notifications_active_outlined),
                    label: const Text('Grant Notification Access'),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'On Android 13+ (if toggle is greyed out):',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Open App Info -> top-right menu -> "Allow restricted settings", '
                          'then return to Notification Access and enable FinSight.',
                          style: GoogleFonts.inter(
                            fontSize: 12,
                            height: 1.4,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        TextButton.icon(
                          onPressed: PaymentNotificationService.openAppDetails,
                          style: TextButton.styleFrom(
                            padding: EdgeInsets.zero,
                            visualDensity: VisualDensity.compact,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: const Icon(
                            Icons.settings_applications_outlined,
                            size: 16,
                          ),
                          label: const Text('Open FinSight App Info'),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
                _buildDiagnosticsCard(scheme),
                const SizedBox(height: 16),
                FilledButton.icon(
                  onPressed: active ? _tryIt : null,
                  icon: const Icon(Icons.play_arrow_rounded),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  label: const Text('Test popup over other apps (5s)'),
                ),
                const SizedBox(height: 22),
                Text(
                  'If popups don\'t appear when FinSight is closed, allow it '
                  'to run in the background: Settings -> Apps -> FinSight -> '
                  'Battery -> Unrestricted.',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    height: 1.4,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildDiagnosticsCard(ColorScheme scheme) {
    final listenerConnected = _diagnostics.listenerConnected;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'Live status',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: _refresh,
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Refresh'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _statusRow(
            scheme,
            'Overlay permission',
            _permission ? 'Allowed' : 'Missing',
            good: _permission,
          ),
          _statusRow(
            scheme,
            'Notification Access',
            _notifPermission ? 'Allowed' : 'Missing',
            good: _notifPermission,
          ),
          _statusRow(
            scheme,
            'Listener service',
            listenerConnected ? 'Connected' : 'Not connected',
            good: listenerConnected,
          ),
          if (_notifPermission && !listenerConnected) ...[
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: _reconnecting ? null : _reconnectListener,
              icon: const Icon(Icons.refresh_rounded, size: 16),
              label: Text(_reconnecting ? 'Reconnecting...' : 'Reconnect listener'),
            ),
          ],
          _statusRow(
            scheme,
            'Last UPI/bank alert',
            _formatLastEvent(),
          ),
          _statusRow(
            scheme,
            'Last parse status',
            _formatParseStatus(),
          ),
          _statusRow(
            scheme,
            'Last popup result',
            _formatOverlayOutcome(),
          ),
        ],
      ),
    );
  }

  Widget _statusRow(
    ColorScheme scheme,
    String label,
    String value, {
    bool? good,
  }) {
    final valueColor = good == null
        ? scheme.onSurfaceVariant
        : (good ? const Color(0xFF00A86B) : const Color(0xFFFD3C4A));
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12,
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.end,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: valueColor,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

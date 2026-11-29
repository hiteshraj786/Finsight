package com.finsight.finsight

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.service.notification.NotificationListenerService
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

object PaymentMethodChannelHandler {
    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isPermissionGranted" -> result.success(
                PaymentNotificationStore.isNotificationAccessEnabled(context)
            )
            "isListenerConnected" -> result.success(
                PaymentNotificationListenerService.isConnected
            )
            "requestRebind" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    try {
                        val component = ComponentName(
                            context,
                            PaymentNotificationListenerService::class.java
                        )
                        NotificationListenerService.requestRebind(component)
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                } else {
                    result.success(false)
                }
            }
            "openSettings" -> {
                val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                result.success(null)
            }
            "openAppDetails" -> {
                val intent = Intent(
                    Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                    Uri.fromParts("package", context.packageName, null)
                ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                context.startActivity(intent)
                result.success(null)
            }
            "isEnabled" -> result.success(
                PaymentNotificationStore.isEnabled(context)
            )
            "setEnabled" -> {
                val enabled = call.arguments as? Boolean ?: true
                PaymentNotificationStore.setEnabled(context, enabled)
                result.success(null)
            }
            "drainPending" -> result.success(
                PaymentNotificationStore.drain(context)
            )
            "recordParseOutcome" -> {
                val status = call.arguments as? String ?: ""
                if (status.isNotEmpty()) {
                    PaymentNotificationStore.recordParseOutcome(context, status)
                }
                result.success(null)
            }
            "getDiagnostics" -> result.success(
                PaymentNotificationStore.getDiagnostics(
                    context,
                    PaymentNotificationListenerService.isConnected
                )
            )
            "showOverlay" -> {
                val heightDp = call.argument<Int>("heightDp") ?: 296
                val title = call.argument<String>("title") ?: "FinSight"
                val content = call.argument<String>("content") ?: "New transaction detected"
                val reloadPayload = call.argument<Any>("reloadPayload")
                result.success(
                    OverlayLauncher.showOverlay(
                        context = context,
                        heightDp = heightDp,
                        title = title,
                        content = content,
                        reloadPayload = reloadPayload
                    )
                )
            }
            "notifyOverlayReload" -> {
                val payload = call.argument<Any>("payload")
                if (payload == null) {
                    result.success(false)
                } else {
                    result.success(OverlayLauncher.notifyOverlayReload(payload))
                }
            }
            "isOverlayActive" -> result.success(OverlayLauncher.isOverlayActive())
            "showFallbackNotification" -> {
                val id = call.argument<Int>("id") ?: 1
                val title = call.argument<String>("title") ?: "New payment detected"
                val body = call.argument<String>("body") ?: "Open FinSight to categorize"
                result.success(
                    OverlayLauncher.showFallbackNotification(
                        context = context,
                        notificationId = id,
                        title = title,
                        body = body
                    )
                )
            }
            else -> result.notImplemented()
        }
    }
}

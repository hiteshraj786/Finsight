package com.finsight.finsight

import android.app.Notification
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

class PaymentNotificationListenerService : NotificationListenerService() {
    companion object {
        private const val TAG = "FinSightNotif"
        const val CHANNEL_MAIN = "com.finsight.finsight/payment_notifications"
        const val CHANNEL_STREAM = "com.finsight.finsight/payment_notifications_stream"
        const val CHANNEL_BG_DONE = "com.finsight.finsight/payment_notifications_bg"

        private const val MAX_TITLE_CHARS = 512
        private const val MAX_TEXT_CHARS = 2048
        private const val BG_ENGINE_TIMEOUT_MS = 25_000L

        @Volatile
        var isConnected: Boolean = false

        @Volatile
        var liveCallback: ((Map<String, Any>) -> Unit)? = null
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private var bgEngine: FlutterEngine? = null
    private var bgCleanupRunnable: Runnable? = null

    override fun onListenerConnected() {
        super.onListenerConnected()
        isConnected = true
        Log.d(TAG, "Listener connected")
    }

    override fun onListenerDisconnected() {
        isConnected = false
        Log.d(TAG, "Listener disconnected")
        super.onListenerDisconnected()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null || sbn.isOngoing) return
        val pkg = sbn.packageName ?: return
        val appName = PaymentNotificationStore.ALLOWED_PACKAGES[pkg] ?: return
        if (!PaymentNotificationStore.isEnabled(applicationContext)) return

        val extras = sbn.notification?.extras ?: return
        val rawTitle = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim().orEmpty()
        val rawTitleBig = extras.getCharSequence(Notification.EXTRA_TITLE_BIG)?.toString()?.trim().orEmpty()
        val effectiveTitle = if (rawTitleBig.length > rawTitle.length) rawTitleBig else rawTitle

        val rawBigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim().orEmpty()
        val rawNormalText = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim().orEmpty()
        var rawText = if (rawBigText.length >= rawNormalText.length) rawBigText else rawNormalText

        if (!rawText.any { it.isDigit() }) {
            val lines = extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)
            if (lines != null && lines.isNotEmpty()) {
                val digitLine = lines
                    .mapNotNull { it?.toString()?.trim() }
                    .lastOrNull { it.isNotEmpty() && it.any { ch -> ch.isDigit() } }
                if (!digitLine.isNullOrEmpty()) {
                    rawText = digitLine
                } else if (rawText.isEmpty()) {
                    rawText = lines
                        .mapNotNull { it?.toString()?.trim() }
                        .filter { it.isNotEmpty() }
                        .joinToString(". ")
                }
            }
        }

        val title = if (effectiveTitle.length > MAX_TITLE_CHARS) {
            effectiveTitle.substring(0, MAX_TITLE_CHARS)
        } else {
            effectiveTitle
        }
        val text = if (rawText.length > MAX_TEXT_CHARS) rawText.substring(0, MAX_TEXT_CHARS) else rawText
        if (title.isEmpty() && text.isEmpty()) return

        val hasDigit = title.any { it.isDigit() } || text.any { it.isDigit() }
        if (!hasDigit) return

        val nowMs = System.currentTimeMillis()
        val signature = "$pkg|$title|$text"
        if (PaymentNotificationStore.isRecentDuplicate(signature, nowMs)) return

        PaymentNotificationStore.recordEventReceived(applicationContext, appName, nowMs)

        val timestamp = if (sbn.postTime > 0) sbn.postTime else nowMs
        val event: Map<String, Any> = mapOf(
            "package" to pkg,
            "appName" to appName,
            "title" to title,
            "text" to text,
            "timestamp" to timestamp
        )

        val callback = liveCallback
        Log.d(TAG, "Captured notification from $appName (live=${callback != null})")
        if (callback != null) {
            mainHandler.post { liveCallback?.invoke(event) }
        } else {
            PaymentNotificationStore.enqueue(applicationContext, event)
            mainHandler.post { dispatchBackgroundFlutter() }
        }
    }

    private fun dispatchBackgroundFlutter() {
        val existingEngine = bgEngine
        if (existingEngine != null) {
            scheduleBgCleanup()
            try {
                MethodChannel(existingEngine.dartExecutor.binaryMessenger, CHANNEL_BG_DONE)
                    .invokeMethod("drainNow", null)
            } catch (t: Throwable) {
                Log.w(TAG, "drainNow dispatch failed: ${t.javaClass.simpleName}")
            }
            return
        }

        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationComplete(applicationContext, null)

            val engine = FlutterEngine(applicationContext)
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL_MAIN)
                .setMethodCallHandler { call, result ->
                    PaymentMethodChannelHandler.handle(applicationContext, call, result)
                }

            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL_BG_DONE)
                .setMethodCallHandler { call, result ->
                    if (call.method == "finished") {
                        result.success(null)
                        mainHandler.post { destroyBgEngine() }
                    } else {
                        result.notImplemented()
                    }
                }

            bgEngine = engine
            scheduleBgCleanup()
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(
                    loader.findAppBundlePath(),
                    "onBackgroundPaymentNotification"
                )
            )
        } catch (t: Throwable) {
            Log.w(TAG, "dispatchBackgroundFlutter failed: ${t.javaClass.simpleName}")
            destroyBgEngine()
        }
    }

    private fun scheduleBgCleanup() {
        bgCleanupRunnable?.let { mainHandler.removeCallbacks(it) }
        val runnable = Runnable { destroyBgEngine() }
        bgCleanupRunnable = runnable
        mainHandler.postDelayed(runnable, BG_ENGINE_TIMEOUT_MS)
    }

    private fun destroyBgEngine() {
        bgCleanupRunnable?.let { mainHandler.removeCallbacks(it) }
        bgCleanupRunnable = null
        try {
            bgEngine?.destroy()
        } catch (_: Exception) {}
        bgEngine = null
    }

    override fun onDestroy() {
        isConnected = false
        mainHandler.post { destroyBgEngine() }
        super.onDestroy()
    }
}

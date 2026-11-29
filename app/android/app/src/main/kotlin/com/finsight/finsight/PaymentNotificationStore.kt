package com.finsight.finsight

import android.content.ComponentName
import android.content.Context
import android.provider.Settings
import org.json.JSONArray
import org.json.JSONObject

object PaymentNotificationStore {
    private const val PREFS_NAME = "finsight_payment_notif_prefs"
    private const val KEY_ENABLED = "enabled"
    private const val KEY_PENDING_EVENTS = "pending_events"
    private const val KEY_LAST_EVENT_APP = "last_event_app"
    private const val KEY_LAST_EVENT_TIME_MS = "last_event_time_ms"
    private const val KEY_LAST_PARSE_STATUS = "last_parse_status"
    private const val KEY_LAST_OVERLAY_STATUS = "last_overlay_status"
    private const val KEY_LAST_OVERLAY_TIME_MS = "last_overlay_time_ms"
    private const val MAX_PENDING_EVENTS = 50
    private const val RECENT_WINDOW_MS = 15_000L
    private const val PRUNE_WINDOW_MS = 60_000L

    private val queueLock = Any()
    private val recentLock = Any()
    private val recentSignatures = HashMap<String, Long>()

    val ALLOWED_PACKAGES: Map<String, String> = mapOf(
        "com.google.android.apps.nbu.paisa.user" to "Google Pay",
        "com.google.android.apps.nbu.paisa.merchant" to "Google Pay Business",
        "com.google.android.apps.walletnfcrel" to "Google Wallet",
        "com.phonepe.app" to "PhonePe",
        "com.phonepe.app.business" to "PhonePe Business",
        "net.one97.paytm" to "Paytm",
        "com.paytm.business" to "Paytm Business",
        "in.org.npci.upiapp" to "BHIM",
        "in.amazon.mShop.android.shopping" to "Amazon Pay",
        "com.dreamplug.androidapp" to "CRED",
        "com.mobikwik_new" to "MobiKwik",
        "com.freecharge.android" to "Freecharge",
        "com.snapwork.hdfc" to "HDFC Bank",
        "com.csam.icici.bank.imobile" to "ICICI iMobile",
        "com.sbi.lotusintouch" to "SBI YONO",
        "com.sbi.SBIFreedomPlus" to "YONO Lite SBI",
        "com.sbi.upi" to "BHIM SBI Pay",
        "com.axis.mobile" to "Axis Mobile",
        "com.msf.kbank.mobile" to "Kotak Bank"
    )

    fun isEnabled(context: Context): Boolean {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        return prefs.getBoolean(KEY_ENABLED, true)
    }

    fun setEnabled(context: Context, enabled: Boolean) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putBoolean(KEY_ENABLED, enabled).apply()
    }

    fun recordEventReceived(context: Context, appName: String, timeMs: Long) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putString(KEY_LAST_EVENT_APP, appName)
            .putLong(KEY_LAST_EVENT_TIME_MS, timeMs)
            .apply()
    }

    fun recordOverlayOutcome(context: Context, status: String, timeMs: Long) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putString(KEY_LAST_OVERLAY_STATUS, status)
            .putLong(KEY_LAST_OVERLAY_TIME_MS, timeMs)
            .apply()
    }

    fun recordParseOutcome(context: Context, status: String) {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit()
            .putString(KEY_LAST_PARSE_STATUS, status)
            .apply()
    }

    fun getDiagnostics(context: Context, isListenerConnected: Boolean): Map<String, Any?> {
        val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val lastEventTime = prefs.getLong(KEY_LAST_EVENT_TIME_MS, 0L)
        val lastOverlayTime = prefs.getLong(KEY_LAST_OVERLAY_TIME_MS, 0L)
        return mapOf(
            "listenerConnected" to isListenerConnected,
            "lastEventApp" to prefs.getString(KEY_LAST_EVENT_APP, null),
            "lastEventTimeMs" to if (lastEventTime > 0L) lastEventTime else null,
            "lastParseStatus" to prefs.getString(KEY_LAST_PARSE_STATUS, null),
            "lastOverlayStatus" to prefs.getString(KEY_LAST_OVERLAY_STATUS, null),
            "lastOverlayTimeMs" to if (lastOverlayTime > 0L) lastOverlayTime else null
        )
    }

    fun isRecentDuplicate(signature: String, nowMs: Long): Boolean {
        synchronized(recentLock) {
            val iterator = recentSignatures.entries.iterator()
            while (iterator.hasNext()) {
                val entry = iterator.next()
                if (nowMs - entry.value > PRUNE_WINDOW_MS) {
                    iterator.remove()
                }
            }
            val previous = recentSignatures[signature]
            if (previous != null && nowMs - previous < RECENT_WINDOW_MS) {
                return true
            }
            recentSignatures[signature] = nowMs
            return false
        }
    }

    fun enqueue(context: Context, event: Map<String, Any>) {
        synchronized(queueLock) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val existingRaw = prefs.getString(KEY_PENDING_EVENTS, "[]") ?: "[]"
            val array = try {
                JSONArray(existingRaw)
            } catch (_: Exception) {
                JSONArray()
            }

            val obj = JSONObject()
            obj.put("package", event["package"] as? String ?: "")
            obj.put("appName", event["appName"] as? String ?: "")
            obj.put("title", event["title"] as? String ?: "")
            obj.put("text", event["text"] as? String ?: "")
            obj.put("timestamp", (event["timestamp"] as? Number)?.toLong() ?: System.currentTimeMillis())
            array.put(obj)

            val bounded = JSONArray()
            val startIndex = if (array.length() > MAX_PENDING_EVENTS) array.length() - MAX_PENDING_EVENTS else 0
            for (i in startIndex until array.length()) {
                bounded.put(array.get(i))
            }

            prefs.edit().putString(KEY_PENDING_EVENTS, bounded.toString()).commit()
        }
    }

    fun drain(context: Context): List<Map<String, Any>> {
        synchronized(queueLock) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val existingRaw = prefs.getString(KEY_PENDING_EVENTS, null) ?: return emptyList()
            prefs.edit().remove(KEY_PENDING_EVENTS).commit()

            val array = try {
                JSONArray(existingRaw)
            } catch (_: Exception) {
                return emptyList()
            }

            val result = ArrayList<Map<String, Any>>(array.length())
            for (i in 0 until array.length()) {
                val obj = array.optJSONObject(i) ?: continue
                result.add(
                    mapOf(
                        "package" to obj.optString("package", ""),
                        "appName" to obj.optString("appName", ""),
                        "title" to obj.optString("title", ""),
                        "text" to obj.optString("text", ""),
                        "timestamp" to obj.optLong("timestamp", System.currentTimeMillis())
                    )
                )
            }
            return result
        }
    }

    fun isNotificationAccessEnabled(context: Context): Boolean {
        val enabledListeners = Settings.Secure.getString(
            context.contentResolver,
            "enabled_notification_listeners"
        ) ?: return false
        val flatComponent = ComponentName(
            context,
            PaymentNotificationListenerService::class.java
        ).flattenToString()
        val shortComponent = "${context.packageName}/.${PaymentNotificationListenerService::class.java.simpleName}"
        return enabledListeners.split(":").any {
            val trimmed = it.trim()
            trimmed.equals(flatComponent, ignoreCase = true) ||
                trimmed.equals(shortComponent, ignoreCase = true)
        }
    }
}

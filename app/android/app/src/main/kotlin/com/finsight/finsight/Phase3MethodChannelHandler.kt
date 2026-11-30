package com.finsight.finsight

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.view.WindowManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.nio.charset.StandardCharsets
import java.util.Locale

class Phase3MethodChannelHandler(private val activity: Activity) {
    companion object {
        const val CHANNEL = "com.finsight.finsight/phase3_native"
        private const val REQUEST_PICK_BACKUP = 9307
        private const val MAX_BACKUP_BYTES = 20 * 1024 * 1024
    }

    private var pendingPickerResult: MethodChannel.Result? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "launchUpiIntent" -> handleLaunchUpiIntent(call, result)
            "setSecureScreen" -> handleSetSecureScreen(call, result)
            "pickBackupFile" -> handlePickBackupFile(result)
            else -> result.notImplemented()
        }
    }

    private fun handleLaunchUpiIntent(call: MethodCall, result: MethodChannel.Result) {
        val upiId = (call.argument<String>("upiId") ?: "").trim()
        val payeeName = (call.argument<String>("payeeName") ?: "Friend").trim()
        val amountPaise = call.argument<Number>("amountPaise")?.toLong() ?: 0L
        val note = (call.argument<String>("note") ?: "Splitwise settlement via FinSight").trim()

        if (upiId.isEmpty() || amountPaise <= 0L) {
            result.success(false)
            return
        }

        val amountRupees = String.format(Locale.US, "%.2f", amountPaise / 100.0)
        val uri = Uri.Builder()
            .scheme("upi")
            .authority("pay")
            .appendQueryParameter("pa", upiId)
            .appendQueryParameter("pn", payeeName)
            .appendQueryParameter("am", amountRupees)
            .appendQueryParameter("cu", "INR")
            .appendQueryParameter("tn", note)
            .build()

        val intent = Intent(Intent.ACTION_VIEW, uri).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        try {
            activity.startActivity(intent)
            result.success(true)
        } catch (_: ActivityNotFoundException) {
            result.success(false)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    private fun handleSetSecureScreen(call: MethodCall, result: MethodChannel.Result) {
        val enabled = call.argument<Boolean>("enabled") ?: false
        activity.runOnUiThread {
            if (enabled) {
                activity.window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
                activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
            result.success(true)
        }
    }

    private fun handlePickBackupFile(result: MethodChannel.Result) {
        if (pendingPickerResult != null) {
            result.error("picker_busy", "A file picker is already active.", null)
            return
        }
        pendingPickerResult = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
        }
        try {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, REQUEST_PICK_BACKUP)
        } catch (_: Exception) {
            pendingPickerResult = null
            result.success(null)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_PICK_BACKUP) return false
        val callback = pendingPickerResult ?: return true
        pendingPickerResult = null

        if (resultCode != Activity.RESULT_OK) {
            callback.success(null)
            return true
        }
        val uri = data?.data
        if (uri == null) {
            callback.success(null)
            return true
        }

        try {
            activity.contentResolver.openInputStream(uri)?.use { stream ->
                val out = ByteArrayOutputStream()
                val buffer = ByteArray(8192)
                var total = 0
                while (true) {
                    val read = stream.read(buffer)
                    if (read <= 0) break
                    total += read
                    if (total > MAX_BACKUP_BYTES) {
                        callback.error("file_too_large", "Backup file exceeds 20 MB limit.", null)
                        return true
                    }
                    out.write(buffer, 0, read)
                }
                callback.success(String(out.toByteArray(), StandardCharsets.UTF_8))
            } ?: callback.success(null)
        } catch (e: Exception) {
            callback.error("read_failed", e.message ?: "Unable to read selected backup file.", null)
        }
        return true
    }
}

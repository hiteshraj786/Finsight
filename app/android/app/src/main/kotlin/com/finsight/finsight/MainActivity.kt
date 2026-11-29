package com.finsight.finsight

import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PaymentNotificationListenerService.CHANNEL_MAIN
        ).setMethodCallHandler { call, result ->
            PaymentMethodChannelHandler.handle(applicationContext, call, result)
        }

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PaymentNotificationListenerService.CHANNEL_STREAM
        ).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                PaymentNotificationListenerService.liveCallback = { event ->
                    mainHandler.post { events?.success(event) }
                }
            }

            override fun onCancel(arguments: Any?) {
                PaymentNotificationListenerService.liveCallback = null
            }
        })
    }
}

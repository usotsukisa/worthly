package com.worthly.worthly

import android.Manifest
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "com.worthly.worthly/auto_record"
        private const val HTTP_CHANNEL = "com.worthly.worthly/native_http"
        private const val REQ_POST_NOTIFICATIONS = 4092
    }

    private var autoRecordChannel: MethodChannel? = null
    private var nativeHttpChannel: MethodChannel? = null
    private val httpExecutor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        autoRecordChannel = channel

        WorthlyNotificationListenerService.onCaptureListener = {
            channel.invokeMethod("onPendingCapture", null)
        }

        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "isSupported" -> result.success(true)
                "hasNotificationPermission" -> result.success(hasNotificationListenerPermission())
                "openNotificationSettings" -> {
                    openNotificationListenerSettings()
                    result.success(true)
                }
                "openAppDetailsSettings" -> {
                    openAppInfoSettings()
                    result.success(true)
                }
                "setConfig" -> {
                    val enabled = call.argument<Boolean>("enabled") ?: false
                    val mode = call.argument<String>("mode") ?: "auto"
                    AutoRecordStore.setConfig(this, enabled, mode)
                    if (enabled && mode == "confirm") {
                        requestPostNotificationsIfNeeded()
                    }
                    result.success(true)
                }
                "drainPending" -> {
                    result.success(AutoRecordStore.drainPending(this))
                }
                else -> result.notImplemented()
            }
        }

        val httpChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, HTTP_CHANNEL)
        nativeHttpChannel = httpChannel
        httpChannel.setMethodCallHandler { call, result ->
            if (call.method != "get") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            val url = call.argument<String>("url")?.trim().orEmpty()
            @Suppress("UNCHECKED_CAST")
            val rawHeaders = call.argument<Map<String, String>>("headers") ?: emptyMap()
            if (url.isEmpty()) {
                result.error("INVALID_URL", "Empty URL", null)
                return@setMethodCallHandler
            }
            val appCtx = applicationContext
            httpExecutor.execute {
                try {
                    val res = NativeHttpClient.get(appCtx, url, rawHeaders)
                    mainHandler.post {
                        result.success(
                            mapOf(
                                "statusCode" to res.statusCode,
                                "body" to res.body,
                            ),
                        )
                    }
                } catch (e: Exception) {
                    val msg = "${e.javaClass.simpleName}: ${e.message ?: "network error"}"
                    mainHandler.post {
                        result.error("HTTP_ERROR", msg, null)
                    }
                }
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        WorthlyNotificationListenerService.onCaptureListener = null
        autoRecordChannel?.setMethodCallHandler(null)
        autoRecordChannel = null
        nativeHttpChannel?.setMethodCallHandler(null)
        nativeHttpChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private fun hasNotificationListenerPermission(): Boolean {
        val cn = ComponentName(this, WorthlyNotificationListenerService::class.java)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
            if (nm != null && nm.isNotificationListenerAccessGranted(cn)) {
                return true
            }
        }
        val flat = Settings.Secure.getString(contentResolver, "enabled_notification_listeners")
            ?: return false
        return flat.split(":").any { entry ->
            ComponentName.unflattenFromString(entry) == cn
        }
    }

    private fun openNotificationListenerSettings() {
        try {
            val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (_: Exception) {
            openAppInfoSettings()
        }
    }

    private fun openAppInfoSettings() {
        try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.fromParts("package", packageName, null)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
        } catch (_: Exception) {
            // Ignore on exotic ROMs without standard settings activity.
        }
    }

    private fun requestPostNotificationsIfNeeded() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            if (!granted) {
                requestPermissions(
                    arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                    REQ_POST_NOTIFICATIONS,
                )
            }
        }
    }
}

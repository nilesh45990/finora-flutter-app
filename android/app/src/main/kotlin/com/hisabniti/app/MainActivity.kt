package com.hisabniti.app

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.database.Cursor
import android.os.Build
import android.provider.Telephony
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.TimeUnit

class MainActivity : FlutterFragmentActivity() {
    private val channelName = "com.hisabniti.app/message_sync"
    private val permissionRequestCode = 7301
    private val messageSyncWindowMillis = TimeUnit.DAYS.toMillis(7)
    private var pendingResult: MethodChannel.Result? = null
    private var pendingPermissionAction: (() -> Unit)? = null
    private var messageSyncChannel: MethodChannel? = null
    private var pendingNavigationRoute: String? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val connectivity = getSystemService(ConnectivityManager::class.java)
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "com.hisabniti.app/network")
            .setStreamHandler(object : EventChannel.StreamHandler {
                private var callback: ConnectivityManager.NetworkCallback? = null
                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    fun publish() {
                        val online = connectivity.getNetworkCapabilities(connectivity.activeNetwork)
                            ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
                        runOnUiThread { events.success(online) }
                    }
                    val listener = object : ConnectivityManager.NetworkCallback() {
                        override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) = publish()
                        override fun onLost(network: Network) = publish()
                    }
                    callback = listener
                    connectivity.registerDefaultNetworkCallback(listener)
                    publish()
                }
                override fun onCancel(arguments: Any?) {
                    callback?.let { connectivity.unregisterNetworkCallback(it) }
                    callback = null
                }
            })
        pendingNavigationRoute = intent?.getStringExtra(FinancialSmsNotification.navigationRouteExtra)
        messageSyncChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
        messageSyncChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "readFinancialMessages" -> requirePermissions(
                    arrayOf(Manifest.permission.READ_SMS),
                    result
                ) { readMessages(call, result) }
                "getAutomaticMessageSyncEnabled" -> {
                    result.success(FinancialSmsSync.isEnabled(this))
                }
                "setAutomaticMessageSyncEnabled" -> configureAutomaticSync(call, result)
                "pauseAutomaticMessageSync" -> {
                    FinancialSmsSync.pauseSession(this)
                    result.success(null)
                }
                "resumeAutomaticMessageSync" -> {
                    result.success(
                        FinancialSmsSync.resumeSession(
                            this,
                            call.argument<String>("api_base"),
                            call.argument<String>("token"),
                            call.argument<String>("owner_id")
                        )
                    )
                }
                "requestMessageSyncNotificationPermission" -> requestNotificationPermission(result)
                "getMessageSyncStatus" -> result.success(
                    messageSyncStatus(call.argument<String>("owner_id"))
                )
                "recordMessageSyncResult" -> {
                    FinancialSmsSync.recordSuccessfulSync(
                        this,
                        call.argument<Number>("scanned")?.toInt() ?: 0,
                        call.argument<Number>("review_count")?.toInt() ?: 0
                    )
                    result.success(null)
                }
                "takePendingNavigationRoute" -> {
                    result.success(pendingNavigationRoute)
                    pendingNavigationRoute = null
                    intent?.removeExtra(FinancialSmsNotification.navigationRouteExtra)
                }
                "clearPendingNavigationRoute" -> {
                    pendingNavigationRoute = null
                    intent?.removeExtra(FinancialSmsNotification.navigationRouteExtra)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val route = intent.getStringExtra(FinancialSmsNotification.navigationRouteExtra) ?: return
        pendingNavigationRoute = route
        messageSyncChannel?.invokeMethod("openNavigationRoute", route)
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        requirePermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), result) {
            result.success(true)
        }
    }

    private fun messageSyncStatus(ownerId: String?): Map<String, Any> = mapOf(
        "enabled" to FinancialSmsSync.isEnabledFor(this, ownerId),
        "sms_permission_granted" to FinancialSmsSync.hasRequiredPermissions(this),
        "notification_permission_granted" to (
            Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
            ),
        "last_sync_at" to FinancialSmsSync.lastSyncAt(this),
        "last_scanned" to FinancialSmsSync.lastScanned(this),
        "last_review_count" to FinancialSmsSync.lastReviewCount(this)
    )

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != permissionRequestCode) return
        val result = pendingResult
        val action = pendingPermissionAction
        pendingResult = null
        pendingPermissionAction = null
        if (action == null || result == null) return
        if (grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }) {
            action()
        } else {
            result.error("SMS_PERMISSION_DENIED", "Message access was not granted.", null)
        }
    }

    private fun configureAutomaticSync(call: MethodCall, result: MethodChannel.Result) {
        val enabled = call.argument<Boolean>("enabled") == true
        if (!enabled) {
            FinancialSmsSync.configure(this, false, null, null, null, null)
            result.success(false)
            return
        }
        val apiBase = call.argument<String>("api_base")
        val token = call.argument<String>("token")
        val deviceId = call.argument<String>("device_id")
        val ownerId = call.argument<String>("owner_id")
        if (apiBase.isNullOrBlank() || token.isNullOrBlank() || deviceId.isNullOrBlank() || ownerId.isNullOrBlank()) {
            result.error("MESSAGE_SYNC_CONFIGURATION_REQUIRED", "Sign in again before enabling automatic sync.", null)
            return
        }
        requirePermissions(
            arrayOf(Manifest.permission.READ_SMS, Manifest.permission.RECEIVE_SMS),
            result
        ) {
            FinancialSmsSync.configure(this, true, apiBase, token, deviceId, ownerId)
            result.success(true)
        }
    }

    private fun requirePermissions(
        permissions: Array<String>,
        result: MethodChannel.Result,
        action: () -> Unit
    ) {
        val missing = permissions.filter {
            checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
        }
        if (missing.isEmpty()) {
            action()
            return
        }
        if (pendingResult != null) {
            result.error("SMS_PERMISSION_BUSY", "Another message permission request is already open.", null)
            return
        }
        pendingResult = result
        pendingPermissionAction = action
        requestPermissions(missing.toTypedArray(), permissionRequestCode)
    }

    private fun readMessages(call: MethodCall, result: MethodChannel.Result) {
        val earliestAllowed = System.currentTimeMillis() - messageSyncWindowMillis
        val requestedSince = call.argument<Number>("since")?.toLong() ?: earliestAllowed
        val since = maxOf(requestedSince, earliestAllowed)
        val limit = (call.argument<Number>("limit")?.toInt() ?: 200).coerceIn(1, 500)
        val messages = mutableListOf<Map<String, Any>>()
        var cursor: Cursor? = null
        try {
            cursor = contentResolver.query(
                Telephony.Sms.Inbox.CONTENT_URI,
                arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS, Telephony.Sms.DATE, Telephony.Sms.BODY),
                "${Telephony.Sms.DATE} >= ?",
                arrayOf(since.toString()),
                "${Telephony.Sms.DATE} DESC"
            )
            if (cursor != null) {
                val idIndex = cursor.getColumnIndexOrThrow(Telephony.Sms._ID)
                val addressIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.ADDRESS)
                val dateIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.DATE)
                val bodyIndex = cursor.getColumnIndexOrThrow(Telephony.Sms.BODY)
                while (cursor.moveToNext() && messages.size < limit) {
                    val body = cursor.getString(bodyIndex)?.trim().orEmpty()
                    if (!FinancialSmsSync.isProbableFinancialMessage(body)) continue
                    messages.add(mapOf(
                        "client_message_id" to cursor.getString(idIndex),
                        "sender" to (cursor.getString(addressIndex) ?: "Unknown"),
                        "received_at" to cursor.getLong(dateIndex),
                        "body" to body
                    ))
                }
            }
            result.success(messages)
        } catch (error: SecurityException) {
            result.error("SMS_PERMISSION_DENIED", "Message access is unavailable.", null)
        } catch (error: Exception) {
            result.error("SMS_READ_FAILED", "Could not read financial messages.", null)
        } finally {
            cursor?.close()
        }
    }

}

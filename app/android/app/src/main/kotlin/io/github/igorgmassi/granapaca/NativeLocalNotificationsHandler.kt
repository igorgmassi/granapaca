package io.github.igorgmassi.granapaca

import android.Manifest
import android.app.Activity
import android.app.AlarmManager
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class NativeLocalNotificationsHandler(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val stateLock = Any()
    private val prefs = activity.getSharedPreferences(
        LocalReminderReceiver.PREFS_NAME,
        Context.MODE_PRIVATE,
    )

    private var destroyed = false
    private var pendingPermissionResult: MethodChannel.Result? = null

    init {
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isSupported" -> result.success(true)
            "getPermissionStatus" -> result.success(getPermissionStatus())
            "requestPermission" -> handleRequestPermission(result)
            "schedule" -> result.success(handleSchedule(call))
            "cancel" -> {
                val id = call.argument<String>("id")?.trim()
                if (!id.isNullOrEmpty()) {
                    cancelReminder(id)
                }
                result.success(null)
            }
            "cancelAll" -> {
                cancelAllReminders()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun onRequestPermissionsResult(
        requestCode: Int,
        grantResults: IntArray,
    ): Boolean {
        if (requestCode != REQUEST_POST_NOTIFICATIONS) {
            return false
        }
        prefs.edit().putBoolean(KEY_PERMISSION_REQUESTED, true).apply()
        val result = synchronized(stateLock) {
            val current = pendingPermissionResult
            pendingPermissionResult = null
            current
        } ?: return true

        val granted = grantResults.isNotEmpty() &&
            grantResults[0] == PackageManager.PERMISSION_GRANTED &&
            LocalReminderReceiver.hasNotificationPermission(activity)
        deliver(result, if (granted) "granted" else "denied")
        return true
    }

    fun onDestroy() {
        val pending = synchronized(stateLock) {
            destroyed = true
            val current = pendingPermissionResult
            pendingPermissionResult = null
            current
        }
        if (pending != null) {
            deliver(pending, "unavailable")
        }
        channel.setMethodCallHandler(null)
    }

    private fun getPermissionStatus(): String {
        val isDestroyed = synchronized(stateLock) { destroyed }
        if (isDestroyed) return "unavailable"
        val manager = activity.getSystemService(NotificationManager::class.java)
            ?: return "unavailable"

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            if (granted) {
                return if (manager.areNotificationsEnabled()) "granted" else "denied"
            }
            val requestedBefore = prefs.getBoolean(KEY_PERMISSION_REQUESTED, false)
            return if (requestedBefore) "denied" else "not_determined"
        }
        return if (manager.areNotificationsEnabled()) "granted" else "denied"
    }

    private fun handleRequestPermission(result: MethodChannel.Result) {
        val isDestroyed = synchronized(stateLock) { destroyed }
        if (isDestroyed || activity.isFinishing || activity.isDestroyed) {
            result.success("unavailable")
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            if (LocalReminderReceiver.hasNotificationPermission(activity)) {
                result.success("granted")
                return
            }
            synchronized(stateLock) {
                if (destroyed) {
                    result.success("unavailable")
                    return
                }
                if (pendingPermissionResult != null) {
                    result.success("unavailable")
                    return
                }
                pendingPermissionResult = result
            }
            activity.requestPermissions(
                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                REQUEST_POST_NOTIFICATIONS,
            )
            return
        }

        val manager = activity.getSystemService(NotificationManager::class.java)
        if (manager == null) {
            result.success("unavailable")
        } else {
            result.success(if (manager.areNotificationsEnabled()) "granted" else "denied")
        }
    }

    private fun handleSchedule(call: MethodCall): String {
        val isDestroyed = synchronized(stateLock) { destroyed }
        if (isDestroyed) return "cancelled"
        if (!LocalReminderReceiver.hasNotificationPermission(activity)) {
            return "denied"
        }

        val reminderId = call.argument<String>("id")?.trim()
        val title = call.argument<String>("title")?.trim()
        val body = call.argument<String>("body")?.trim()
        if (reminderId.isNullOrEmpty() || title.isNullOrEmpty() || body.isNullOrEmpty()) {
            return "failed"
        }

        val triggerAtEpochMs = call.argument<Number>("triggerAtEpochMs")?.toLong()
        val notificationId = synchronized(stateLock) { resolveNotificationId(reminderId) }
        LocalReminderReceiver.ensureChannel(activity)

        val nowMs = System.currentTimeMillis()
        if (triggerAtEpochMs == null || triggerAtEpochMs <= nowMs) {
            cancelAlarmOnly(notificationId, reminderId)
            LocalReminderReceiver.removePersistedReminder(activity, reminderId)
            LocalReminderReceiver.showNotification(activity, notificationId, title, body)
            return "scheduled"
        }

        return try {
            val scheduled = LocalReminderReceiver.scheduleAlarm(
                context = activity,
                notificationId = notificationId,
                reminderId = reminderId,
                triggerAtEpochMs = triggerAtEpochMs,
                title = title,
                body = body,
            )
            if (!scheduled) return "unavailable"
            LocalReminderReceiver.persistScheduledReminder(
                context = activity,
                notificationId = notificationId,
                reminderId = reminderId,
                triggerAtEpochMs = triggerAtEpochMs,
                title = title,
                body = body,
            )
            "scheduled"
        } catch (_: SecurityException) {
            "denied"
        } catch (_: RuntimeException) {
            "failed"
        }
    }

    private fun cancelReminder(reminderId: String) {
        val notificationId = synchronized(stateLock) {
            val key = LocalReminderReceiver.KEY_ID_PREFIX + reminderId
            val schedKey = LocalReminderReceiver.KEY_SCHEDULED_PREFIX + reminderId
            val hasId = prefs.contains(key)
            val hasSched = prefs.contains(schedKey)
            if (!hasId && !hasSched) return@synchronized null
            val id = prefs.getInt(key, -1)
            prefs.edit()
                .remove(key)
                .remove(schedKey)
                .apply()
            if (id >= 0) id else null
        } ?: return

        cancelAlarmOnly(notificationId, reminderId)
        val manager = activity.getSystemService(NotificationManager::class.java)
        manager?.cancel(notificationId)
    }

    private fun cancelAllReminders() {
        val entries = synchronized(stateLock) {
            val map = mutableListOf<Pair<String, Int>>()
            val editor = prefs.edit()
            for ((key, value) in prefs.all) {
                if (key.startsWith(LocalReminderReceiver.KEY_ID_PREFIX) &&
                    value is Int &&
                    value >= 0
                ) {
                    map.add(key.removePrefix(LocalReminderReceiver.KEY_ID_PREFIX) to value)
                    editor.remove(key)
                } else if (key.startsWith(LocalReminderReceiver.KEY_SCHEDULED_PREFIX)) {
                    editor.remove(key)
                }
            }
            editor.apply()
            map
        }

        val manager = activity.getSystemService(NotificationManager::class.java)
        for ((reminderId, notificationId) in entries) {
            cancelAlarmOnly(notificationId, reminderId)
            manager?.cancel(notificationId)
        }
    }

    private fun cancelAlarmOnly(notificationId: Int, reminderId: String) {
        val alarmManager = activity.getSystemService(AlarmManager::class.java) ?: return
        val intent = LocalReminderReceiver.buildReceiverIntent(
            activity,
            notificationId,
            reminderId,
            "",
            "",
        )
        val existing = PendingIntent.getBroadcast(
            activity,
            notificationId,
            intent,
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (existing != null) {
            alarmManager.cancel(existing)
            existing.cancel()
        }
    }

    private fun resolveNotificationId(reminderId: String): Int {
        val key = LocalReminderReceiver.KEY_ID_PREFIX + reminderId
        val existing = prefs.getInt(key, -1)
        if (existing >= 0) return existing
        val nextId = prefs.getInt(KEY_NEXT_ID, INITIAL_NOTIFICATION_ID)
        prefs.edit()
            .putInt(key, nextId)
            .putInt(KEY_NEXT_ID, nextId + 1)
            .apply()
        return nextId
    }

    private fun deliver(result: MethodChannel.Result, value: String) {
        if (Looper.myLooper() == Looper.getMainLooper()) {
            result.success(value)
        } else {
            mainHandler.post { result.success(value) }
        }
    }

    companion object {
        const val CHANNEL_NAME = "io.github.igorgmassi.granapaca/local_notifications"
        private const val KEY_PERMISSION_REQUESTED = "permission_requested"
        private const val KEY_NEXT_ID = "next_notification_id"
        private const val INITIAL_NOTIFICATION_ID = 1000
        private const val REQUEST_POST_NOTIFICATIONS = 4102
    }
}

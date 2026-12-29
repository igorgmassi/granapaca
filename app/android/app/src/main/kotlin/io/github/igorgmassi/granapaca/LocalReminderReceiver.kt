package io.github.igorgmassi.granapaca

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import org.json.JSONException
import org.json.JSONObject

class LocalReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_MY_PACKAGE_REPLACED,
            -> {
                reschedulePersistedReminders(context)
                return
            }

            ACTION_TRIGGER_REMINDER,
            null,
            -> {
                val reminderId = intent.getStringExtra(EXTRA_REMINDER_ID)?.trim()
                if (!reminderId.isNullOrEmpty()) {
                    removePersistedReminder(context, reminderId)
                }
                val notificationId = intent.getIntExtra(EXTRA_NOTIFICATION_ID, -1)
                if (notificationId < 0) return

                val title = intent.getStringExtra(EXTRA_TITLE)?.takeIf { it.isNotBlank() }
                    ?: "Lembrete do GranaPaCá"
                val body = intent.getStringExtra(EXTRA_BODY)?.takeIf { it.isNotBlank() }
                    ?: "Abra o GranaPaCá para conferir seus lembretes."

                showNotification(context, notificationId, title, body)
            }
        }
    }

    companion object {
        const val CHANNEL_ID = "granapaca_local_reminders"
        const val PREFS_NAME = "granapaca_local_notifications"
        const val ACTION_TRIGGER_REMINDER =
            "io.github.igorgmassi.granapaca.ACTION_LOCAL_REMINDER"
        const val EXTRA_NOTIFICATION_ID = "notificationId"
        const val EXTRA_REMINDER_ID = "reminderId"
        const val EXTRA_TITLE = "title"
        const val EXTRA_BODY = "body"
        const val KEY_ID_PREFIX = "rem_"
        const val KEY_SCHEDULED_PREFIX = "sched_"

        private const val JSON_NOTIFICATION_ID = "notificationId"
        private const val JSON_REMINDER_ID = "reminderId"
        private const val JSON_TRIGGER_AT_EPOCH_MS = "triggerAtEpochMs"
        private const val JSON_TITLE = "title"
        private const val JSON_BODY = "body"

        fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            if (manager.getNotificationChannel(CHANNEL_ID) != null) return
            val channel = NotificationChannel(
                CHANNEL_ID,
                "Lembretes do GranaPaCá",
                NotificationManager.IMPORTANCE_DEFAULT,
            ).apply {
                description = "Avisos discretos de vencimento de fatura e backup cifrado (.gpaca)."
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            }
            manager.createNotificationChannel(channel)
        }

        fun hasNotificationPermission(context: Context): Boolean {
            val manager = context.getSystemService(NotificationManager::class.java) ?: return false
            if (!manager.areNotificationsEnabled()) return false
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                return context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                    PackageManager.PERMISSION_GRANTED
            }
            return true
        }

        fun buildReceiverIntent(
            context: Context,
            notificationId: Int,
            reminderId: String,
            title: String,
            body: String,
        ): Intent = Intent(context, LocalReminderReceiver::class.java).apply {
            action = ACTION_TRIGGER_REMINDER
            putExtra(EXTRA_NOTIFICATION_ID, notificationId)
            putExtra(EXTRA_REMINDER_ID, reminderId)
            putExtra(EXTRA_TITLE, title)
            putExtra(EXTRA_BODY, body)
        }

        fun scheduleAlarm(
            context: Context,
            notificationId: Int,
            reminderId: String,
            triggerAtEpochMs: Long,
            title: String,
            body: String,
        ): Boolean {
            val alarmManager = context.getSystemService(AlarmManager::class.java) ?: return false
            val intent = buildReceiverIntent(context, notificationId, reminderId, title, body)
            val pendingIntent = PendingIntent.getBroadcast(
                context,
                notificationId,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            alarmManager.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                triggerAtEpochMs,
                pendingIntent,
            )
            return true
        }

        fun persistScheduledReminder(
            context: Context,
            notificationId: Int,
            reminderId: String,
            triggerAtEpochMs: Long,
            title: String,
            body: String,
        ) {
            val payload = JSONObject()
                .put(JSON_NOTIFICATION_ID, notificationId)
                .put(JSON_REMINDER_ID, reminderId)
                .put(JSON_TRIGGER_AT_EPOCH_MS, triggerAtEpochMs)
                .put(JSON_TITLE, title)
                .put(JSON_BODY, body)
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().putString(KEY_SCHEDULED_PREFIX + reminderId, payload.toString()).apply()
        }

        fun removePersistedReminder(context: Context, reminderId: String) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            prefs.edit().remove(KEY_SCHEDULED_PREFIX + reminderId).apply()
        }

        fun reschedulePersistedReminders(context: Context) {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val nowMs = System.currentTimeMillis()
            val canNotify = hasNotificationPermission(context)
            val snapshot = prefs.all.toMap()
            val keysToRemove = mutableListOf<String>()

            if (canNotify) {
                ensureChannel(context)
            }

            for ((key, value) in snapshot) {
                if (!key.startsWith(KEY_SCHEDULED_PREFIX)) continue
                val raw = value as? String
                if (raw.isNullOrBlank()) {
                    keysToRemove.add(key)
                    continue
                }
                val json = try {
                    JSONObject(raw)
                } catch (_: JSONException) {
                    keysToRemove.add(key)
                    continue
                }

                val notificationId = json.optInt(JSON_NOTIFICATION_ID, -1)
                val reminderId = json.optString(JSON_REMINDER_ID, "").trim()
                val triggerAtEpochMs = json.optLong(JSON_TRIGGER_AT_EPOCH_MS, -1L)
                val title = json.optString(JSON_TITLE, "").trim()
                val body = json.optString(JSON_BODY, "").trim()

                if (notificationId < 0 ||
                    reminderId.isEmpty() ||
                    title.isEmpty() ||
                    body.isEmpty() ||
                    triggerAtEpochMs <= nowMs
                ) {
                    keysToRemove.add(key)
                    if (reminderId.isNotEmpty()) {
                        keysToRemove.add(KEY_ID_PREFIX + reminderId)
                    }
                    continue
                }

                if (!canNotify) continue

                try {
                    scheduleAlarm(
                        context = context,
                        notificationId = notificationId,
                        reminderId = reminderId,
                        triggerAtEpochMs = triggerAtEpochMs,
                        title = title,
                        body = body,
                    )
                } catch (_: SecurityException) {
                } catch (_: RuntimeException) {
                }
            }

            if (keysToRemove.isNotEmpty()) {
                val editor = prefs.edit()
                for (key in keysToRemove) {
                    editor.remove(key)
                }
                editor.apply()
            }
        }

        fun showNotification(
            context: Context,
            notificationId: Int,
            title: String,
            body: String,
        ) {
            if (!hasNotificationPermission(context)) return
            ensureChannel(context)
            val manager = context.getSystemService(NotificationManager::class.java) ?: return

            val launchIntent = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
            val contentIntent = PendingIntent.getActivity(
                context,
                notificationId,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )

            val smallIcon = R.drawable.ic_stat_notification
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }

            val publicBuilder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION")
                Notification.Builder(context)
            }

            val publicNotification = publicBuilder
                .setSmallIcon(smallIcon)
                .setContentTitle("GranaPaCá")
                .setContentText("Novo lembrete disponível no app.")
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setAutoCancel(true)
                .build()

            val notification = builder
                .setSmallIcon(smallIcon)
                .setContentTitle(title)
                .setContentText(body)
                .setContentIntent(contentIntent)
                .setVisibility(Notification.VISIBILITY_PRIVATE)
                .setPublicVersion(publicNotification)
                .setAutoCancel(true)
                .build()

            try {
                manager.notify(notificationId, notification)
            } catch (_: SecurityException) {
            }
        }
    }
}

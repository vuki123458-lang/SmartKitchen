package app.smartkitchen.smartkitchen

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONObject

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED -> {
                val prefs = context.getSharedPreferences("smartkitchen_alarms", Context.MODE_PRIVATE)
                for ((key, value) in prefs.all) {
                    if (!key.startsWith("alarm:") || value !is String) continue
                    runCatching { schedule(context, JSONObject(value)) }
                }
                if (intent.action == Intent.ACTION_BOOT_COMPLETED && prefs.getBoolean("boot", false)) {
                    if (Build.VERSION.SDK_INT < 29) {
                        runCatching { context.startActivity(Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
                    } else {
                        post(context, 20, "startup", "SmartKitchen", "Otvori tablu · Open dashboard")
                    }
                }
            }
            alarmAction -> {
                val id = intent.getIntExtra("id", -1)
                val prefs = context.getSharedPreferences("smartkitchen_alarms", Context.MODE_PRIVATE)
                val payload = prefs.getString("alarm:$id", null) ?: return
                val entry = JSONObject(payload)
                if (entry.getLong("when") != intent.getLongExtra("when", 0L)) return
                prefs.edit().remove("alarm:$id").apply()
                post(context, id, entry.getString("category"), entry.getString("title"), entry.getString("body"))
            }
        }
    }

    companion object {
        private const val alarmAction = "app.smartkitchen.smartkitchen.REMINDER"
        private const val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

        fun allowed(context: Context): Boolean =
            context.getSystemService(NotificationManager::class.java).areNotificationsEnabled()

        fun replace(context: Context, desired: List<JSONObject>) {
            val prefs = context.getSharedPreferences("smartkitchen_alarms", Context.MODE_PRIVATE)
            val ids = desired.map { it.getInt("id") }.toSet()
            prefs.all.keys.filter { it.startsWith("alarm:") }.mapNotNull { it.substringAfter(':').toIntOrNull() }
                .filter { it !in ids }.forEach { cancel(context, it) }
            for (entry in desired) {
                val id = entry.getInt("id")
                if (prefs.getString("alarm:$id", null) != entry.toString()) schedule(context, entry)
            }
        }

        fun schedule(context: Context, entry: JSONObject) {
            val id = entry.getInt("id")
            val whenMillis = entry.getLong("when")
            if (whenMillis <= System.currentTimeMillis()) {
                cancel(context, id)
                return
            }
            val intent = Intent(context, ReminderReceiver::class.java).setAction(alarmAction)
                .putExtra("id", id).putExtra("when", whenMillis)
            val pending = PendingIntent.getBroadcast(context, id, intent, pendingFlags)
            val manager = context.getSystemService(AlarmManager::class.java)
            if (entry.getString("category") == "timers" &&
                (Build.VERSION.SDK_INT < 31 || manager.canScheduleExactAlarms())) {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMillis, pending)
            } else {
                manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, whenMillis, pending)
            }
            context.getSharedPreferences("smartkitchen_alarms", Context.MODE_PRIVATE)
                .edit().putString("alarm:$id", entry.toString()).apply()
        }

        fun cancel(context: Context, id: Int) {
            val intent = Intent(context, ReminderReceiver::class.java).setAction(alarmAction)
            val pending = PendingIntent.getBroadcast(context, id, intent, PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE)
            if (pending != null) {
                context.getSystemService(AlarmManager::class.java).cancel(pending)
                pending.cancel()
            }
            context.getSharedPreferences("smartkitchen_alarms", Context.MODE_PRIVATE).edit().remove("alarm:$id").apply()
        }

        @Suppress("DEPRECATION")
        private fun post(context: Context, id: Int, category: String, title: String, body: String) {
            if (!allowed(context)) return
            val manager = context.getSystemService(NotificationManager::class.java)
            val channelId = "smartkitchen_$category"
            val importance = if (category == "timers") NotificationManager.IMPORTANCE_HIGH else NotificationManager.IMPORTANCE_DEFAULT
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(NotificationChannel(channelId, title, importance))
                Notification.Builder(context, channelId)
            } else Notification.Builder(context).setDefaults(Notification.DEFAULT_SOUND)
            val launch = PendingIntent.getActivity(context, 0, Intent(context, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP), pendingFlags)
            manager.notify(id, builder.setContentTitle(title).setContentText(body)
                .setStyle(Notification.BigTextStyle().bigText(body))
                .setSmallIcon(android.R.drawable.ic_dialog_info).setAutoCancel(true).setContentIntent(launch).build())
        }
    }
}

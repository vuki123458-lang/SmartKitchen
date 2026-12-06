package app.smartkitchen.smartkitchen

import android.Manifest
import android.app.AlarmManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.speech.tts.TextToSpeech
import android.view.View
import android.view.WindowInsets
import android.view.WindowInsetsController
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.Locale
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    private var speech: TextToSpeech? = null
    private var speechReady = false
    private var permissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(engine: FlutterEngine) {
        super.configureFlutterEngine(engine)
        MethodChannel(engine.dartExecutor.binaryMessenger, "smartkitchen/device")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "display" -> {
                            if (call.argument<Boolean>("keepOn") == true) {
                                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            } else {
                                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                            }
                            val brightness = call.argument<Number>("brightness")?.toFloat() ?: -1f
                            window.attributes = window.attributes.apply { screenBrightness = brightness }
                            getSharedPreferences("smartkitchen_alarms", MODE_PRIVATE).edit()
                                .putBoolean("boot", call.argument<Boolean>("boot") == true).apply()
                            result.success(null)
                        }
                        "immersive" -> {
                            immersive(call.arguments == true)
                            result.success(null)
                        }
                        "speak" -> readStep(call.argument<String>("text").orEmpty(),
                            call.argument<String>("locale") ?: "en-US", result)
                        "stopSpeech" -> {
                            speech?.stop()
                            result.success(null)
                        }
                        "notifications" -> {
                            if (Build.VERSION.SDK_INT >= 33 &&
                                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                                permissionResult?.success(false)
                                permissionResult = result
                                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 504)
                            } else {
                                result.success(ReminderReceiver.allowed(this))
                            }
                        }
                        "exactAlarmSettings" -> {
                            if (Build.VERSION.SDK_INT >= 31 && !getSystemService(AlarmManager::class.java).canScheduleExactAlarms()) {
                                startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:$packageName")))
                            }
                            result.success(null)
                        }
                        "alarms" -> {
                            val alarms = call.arguments as List<*>
                            ReminderReceiver.replace(this, alarms.map { JSONObject(it as Map<*, *>) })
                            result.success(null)
                        }
                        "alarm" -> {
                            ReminderReceiver.schedule(this, JSONObject(call.arguments as Map<*, *>))
                            result.success(null)
                        }
                        "cancel" -> {
                            ReminderReceiver.cancel(this, call.arguments as Int)
                            result.success(null)
                        }
                        "getSecret" -> result.success(SecretStore.read(this, call.arguments as String))
                        "setSecret" -> {
                            SecretStore.write(this, call.argument<String>("id") ?: error("Missing key"),
                                call.argument<String>("value"))
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (exception: Exception) {
                    result.error("device_error", exception.javaClass.simpleName, null)
                }
            }
    }

    private fun readStep(text: String, language: String, result: MethodChannel.Result) {
        fun speakNow() {
            val engine = speech ?: return result.error("voice", "No speech engine", null)
            val available = engine.setLanguage(Locale.forLanguageTag(language))
            if (available < 0) {
                result.error("voice", "Language unavailable", null)
            } else {
                val spoken = engine.speak(text.take(3800), TextToSpeech.QUEUE_FLUSH, null, "smartkitchen-step")
                if (spoken == TextToSpeech.SUCCESS) result.success(null)
                else result.error("voice", "Speech unavailable", null)
            }
        }
        if (speechReady) {
            speakNow()
        } else if (speech == null) {
            speech = TextToSpeech(this) { status ->
                runOnUiThread {
                    speechReady = status == TextToSpeech.SUCCESS
                    if (speechReady) {
                        speakNow()
                    } else {
                        speech?.shutdown()
                        speech = null
                        result.error("voice", "Speech unavailable", null)
                    }
                }
            }
        } else {
            result.error("voice", "Voice is starting", null)
        }
    }

    @Suppress("DEPRECATION")
    private fun immersive(enabled: Boolean) {
        if (Build.VERSION.SDK_INT >= 30) {
            val controller = window.insetsController ?: return
            controller.systemBarsBehavior = WindowInsetsController.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            if (enabled) controller.hide(WindowInsets.Type.systemBars())
            else controller.show(WindowInsets.Type.systemBars())
        } else {
            window.decorView.systemUiVisibility = if (enabled) {
                View.SYSTEM_UI_FLAG_FULLSCREEN or View.SYSTEM_UI_FLAG_HIDE_NAVIGATION or View.SYSTEM_UI_FLAG_IMMERSIVE_STICKY
            } else 0
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 504) {
            permissionResult?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            permissionResult = null
        }
    }

    override fun onDestroy() {
        speech?.stop()
        speech?.shutdown()
        speech = null
        super.onDestroy()
    }
}

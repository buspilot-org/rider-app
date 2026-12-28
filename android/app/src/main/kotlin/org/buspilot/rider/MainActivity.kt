package org.buspilot.rider

import android.app.NotificationChannel
import android.app.NotificationManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import com.android.installreferrer.api.InstallReferrerClient
import com.android.installreferrer.api.InstallReferrerStateListener
import java.util.concurrent.atomic.AtomicBoolean

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.buspilot.rider/notifications")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    // The channels the engine sends to (arrival_alerts,
                    // trip_changes, news), named in the app's language.
                    // Creating an existing channel again only updates its
                    // name, so the user's own channel settings stay. News
                    // makes a sound but does not pop up over other apps.
                    "createChannels" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                            val names = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                            val manager = getSystemService(NotificationManager::class.java)
                            for ((id, name) in names) {
                                if (id !is String || name !is String) continue
                                val importance = if (id == "news") {
                                    NotificationManager.IMPORTANCE_DEFAULT
                                } else {
                                    NotificationManager.IMPORTANCE_HIGH
                                }
                                manager.createNotificationChannel(NotificationChannel(id, name, importance))
                            }
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.buspilot.rider/install_referrer")
            .setMethodCallHandler { call, result ->
                if (call.method == "read") readInstallReferrer(result) else result.notImplemented()
            }
        // The Android release ("15") for the feedback email (rider-app#103);
        // Dart only sees the kernel version.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "org.buspilot.rider/system")
            .setMethodCallHandler { call, result ->
                if (call.method == "osVersion") result.success(Build.VERSION.RELEASE) else result.notImplemented()
            }
        SavedMapText.register(flutterEngine.dartExecutor.binaryMessenger)
    }

    /// The Play install referrer (what the store link carried in
    /// `referrer=`), or null. Answers exactly once.
    private fun readInstallReferrer(result: MethodChannel.Result) {
        val client = InstallReferrerClient.newBuilder(this).build()
        val handler = Handler(Looper.getMainLooper())
        val answered = AtomicBoolean(false)
        fun answer(value: String?) {
            if (!answered.compareAndSet(false, true)) return
            handler.post { result.success(value) }
            try {
                client.endConnection()
            } catch (_: Exception) {
            }
        }
        // Play never called back: give up (the app asks again next start).
        handler.postDelayed({
            if (answered.compareAndSet(false, true)) {
                result.error("timeout", "no answer from Play", null)
                try {
                    client.endConnection()
                } catch (_: Exception) {
                }
            }
        }, 4000)
        try {
            client.startConnection(object : InstallReferrerStateListener {
                override fun onInstallReferrerSetupFinished(responseCode: Int) {
                    val value = if (responseCode == InstallReferrerClient.InstallReferrerResponse.OK) {
                        try {
                            client.installReferrer.installReferrer
                        } catch (_: Exception) {
                            null
                        }
                    } else {
                        null
                    }
                    answer(value)
                }

                override fun onInstallReferrerServiceDisconnected() {
                    answer(null)
                }
            })
        } catch (_: Exception) {
            answer(null)
        }
    }
}

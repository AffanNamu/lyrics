package com.lyricsstudio.background_render

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Starts/updates/stops [RenderService] so a render keeps running when the user leaves the app. */
class BackgroundRenderPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, ActivityAware {
    private lateinit var channel: MethodChannel
    private lateinit var context: Context
    private var activity: Activity? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "lyrics_studio/background_render")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "start" -> {
                    askNotificationPermission()
                    send(RenderService.ACTION_START, call.argument<String>("title"), call.argument<String>("subtitle"), 0.0)
                }
                "update" -> send(RenderService.ACTION_UPDATE, null, call.argument<String>("subtitle"), call.argument<Double>("fraction") ?: 0.0)
                "deviceInfo" -> {
                    val am = context.getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
                    val mi = android.app.ActivityManager.MemoryInfo().also { am.getMemoryInfo(it) }
                    return result.success(mapOf("model" to "${Build.MANUFACTURER} ${Build.MODEL} Android ${Build.VERSION.RELEASE}", "availableMb" to (mi.availMem / 1048576).toInt()))
                }
                "stop" -> RenderService.stop(context, call.argument<Boolean>("success") ?: true, call.argument<String>("message"))
                else -> return result.notImplemented()
            }
            result.success(null)
        } catch (e: Exception) {
            // e.g. the system refuses a foreground service: the render still runs while the app is open.
            result.error("background_render", e.message, null)
        }
    }

    private fun send(action: String, title: String?, subtitle: String?, fraction: Double) {
        if (action == RenderService.ACTION_UPDATE && !RenderService.running) return
        val i = Intent(context, RenderService::class.java).setAction(action)
            .putExtra("title", title).putExtra("subtitle", subtitle).putExtra("fraction", fraction)
        if (action == RenderService.ACTION_START && Build.VERSION.SDK_INT >= 26) context.startForegroundService(i) else context.startService(i)
    }

    private fun askNotificationPermission() {
        val a = activity ?: return
        if (Build.VERSION.SDK_INT >= 33 && a.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            a.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4711)
        }
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) { activity = binding.activity }
    override fun onDetachedFromActivityForConfigChanges() { activity = null }
    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) { activity = binding.activity }
    override fun onDetachedFromActivity() { activity = null }
}

package com.cantfocus.mobile

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel

/**
 * 通知栏计时的「宿主」。
 *
 * 职责划分：
 * - **Dart 是唯一的计时事实来源**：秒数由时间戳推算，状态存在 SQLite；
 *   这里只负责把 Dart 推过来的样子画成通知，以及把按钮点击回传给 Dart。
 * - **不在这里累加时间**：通知里的数字由系统 Chronometer 自己走
 *   （`setUsesChronometer`），不需要每秒唤醒应用，也就不会耗电。
 * - 进程被回收后系统会重启前台服务（START_STICKY），那时 Flutter 引擎还没
 *   起来，服务从本地快照重建通知；真正的结算仍然等应用下次打开时由
 *   `TimerController.restore()` 完成——不会因为进程死了就把计时当结束。
 */
object FocusTimerNotifications {

    const val CHANNEL_ID = "focus_timer_ongoing"
    const val NOTIFICATION_ID = 4101

    private const val PREFS = "focus_flow_timer_notification"
    private const val METHOD_CHANNEL = "focus_flow/timer_notification"

    const val ACTION_UPDATE = "com.cantfocus.mobile.TIMER_UPDATE"
    const val ACTION_CLEAR = "com.cantfocus.mobile.TIMER_CLEAR"
    const val ACTION_PAUSE = "com.cantfocus.mobile.TIMER_PAUSE"
    const val ACTION_RESUME = "com.cantfocus.mobile.TIMER_RESUME"
    const val ACTION_FINISH = "com.cantfocus.mobile.TIMER_FINISH"

    private var channel: MethodChannel? = null
    private var activity: MainActivity? = null

    // -------------------------------------------------------------------------
    // 与 Dart 的连接
    // -------------------------------------------------------------------------

    fun bind(engine: io.flutter.embedding.engine.FlutterEngine, host: MainActivity) {
        activity = host
        val methodChannel = MethodChannel(
            engine.dartExecutor.binaryMessenger,
            METHOD_CHANNEL
        )
        channel = methodChannel
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "sync" -> {
                    val args = call.arguments as? Map<*, *>
                    apply(host, fromArgs(args))
                    result.success(true)
                }
                "clear" -> {
                    clear(host)
                    result.success(true)
                }
                "platformReady" -> result.success(true)
                "permissionStatus" -> result.success(notificationsEnabled(host))
                "requestPermission" -> {
                    requestPermission(host)
                    result.success(notificationsEnabled(host))
                }
                "openSettings" -> {
                    openNotificationSettings(host)
                    result.success(true)
                }
                "consumePendingAction" -> {
                    val pending = MainActivity.pendingTimerAction
                    MainActivity.pendingTimerAction = null
                    result.success(pending)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun detach() {
        channel = null
        activity = null
    }

    /** 系统权限弹窗的结果交回 Dart（设置页刷新状态用） */
    fun onPermissionResult(granted: Boolean) {
        try {
            channel?.invokeMethod("permissionResult", granted)
        } catch (_: Exception) {
            // 引擎已销毁：下次进设置页会重新查询
        }
    }

    /**
     * 通知 / 小组件按钮：优先交给活着的 Flutter 引擎，否则打开应用执行。
     *
     * [fallback] 是「应用进程已经不在了」时用来拉起界面的 Context：桌面小组件
     * 的点击发生在 [android.content.BroadcastReceiver] 里，此时 [activity] 是 null，
     * 不传这个参数就会直接 return，表现为点了没反应。
     */
    fun deliverAction(action: String, fallback: Context? = null) {
        val mapped = when (action) {
            ACTION_PAUSE, "pause" -> "pause"
            ACTION_RESUME, "resume" -> "resume"
            ACTION_FINISH, "finish" -> "finish"
            "openHome" -> "openHome"
            else -> "openTimer"
        }
        val running = channel
        if (running != null) {
            try {
                running.invokeMethod("onAction", mapped)
                return
            } catch (_: Exception) {
                // 落到下面的「打开应用」
            }
        }
        MainActivity.pendingTimerAction = mapped
        // 动作已经记在 pendingTimerAction 上：就算这里拿不到 Context，
        // 下次启动应用时也会执行。
        val context: Context = activity?.applicationContext ?: fallback ?: return
        try {
            val intent = Intent(context, MainActivity::class.java).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                putExtra(MainActivity.EXTRA_TIMER_ACTION, mapped)
            }
            context.startActivity(intent)
        } catch (_: Exception) {
            // 打不开界面时最坏是这次操作没生效，通知仍在
        }
    }

    // -------------------------------------------------------------------------
    // 状态快照
    // -------------------------------------------------------------------------

    data class Snapshot(
        val status: String,
        val title: String,
        val text: String,
        val bigText: String,
        val startMs: Long,
        val endMs: Long,
        val countdown: Boolean,
        val elapsedSeconds: Int,
        val pauseLabel: String,
        val resumeLabel: String,
        val finishLabel: String,
        val channelName: String,
        val channelDescription: String,
        val canPause: Boolean
    )

    private fun fromArgs(args: Map<*, *>?): Snapshot? {
        if (args == null) {
            return null
        }
        val status = args["status"] as? String ?: return null
        if (status != "running" && status != "paused") {
            return null
        }
        return Snapshot(
            status = status,
            title = args["title"] as? String ?: "",
            text = args["text"] as? String ?: "",
            bigText = (args["bigText"] as? String) ?: (args["text"] as? String ?: ""),
            startMs = (args["startMs"] as? Number)?.toLong() ?: 0L,
            endMs = (args["endMs"] as? Number)?.toLong() ?: 0L,
            countdown = args["countdown"] == true,
            elapsedSeconds = (args["elapsedSeconds"] as? Number)?.toInt() ?: 0,
            pauseLabel = args["pauseLabel"] as? String ?: "暂停",
            resumeLabel = args["resumeLabel"] as? String ?: "继续",
            finishLabel = args["finishLabel"] as? String ?: "结束",
            channelName = args["channelName"] as? String ?: "计时",
            channelDescription = args["channelDescription"] as? String ?: "",
            canPause = args["canPause"] != false
        )
    }

    fun readState(context: Context): Snapshot? {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (!prefs.contains("status")) {
            return null
        }
        return Snapshot(
            status = prefs.getString("status", "paused") ?: "paused",
            title = prefs.getString("title", "") ?: "",
            text = prefs.getString("text", "") ?: "",
            bigText = prefs.getString("bigText", "") ?: "",
            startMs = prefs.getLong("startMs", 0L),
            endMs = prefs.getLong("endMs", 0L),
            countdown = prefs.getBoolean("countdown", false),
            elapsedSeconds = prefs.getInt("elapsedSeconds", 0),
            pauseLabel = prefs.getString("pauseLabel", "暂停") ?: "暂停",
            resumeLabel = prefs.getString("resumeLabel", "继续") ?: "继续",
            finishLabel = prefs.getString("finishLabel", "结束") ?: "结束",
            channelName = prefs.getString("channelName", "计时") ?: "计时",
            channelDescription = prefs.getString("channelDescription", "") ?: "",
            canPause = prefs.getBoolean("canPause", true)
        )
    }

    private fun saveState(context: Context, state: Snapshot) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("status", state.status)
            .putString("title", state.title)
            .putString("text", state.text)
            .putString("bigText", state.bigText)
            .putLong("startMs", state.startMs)
            .putLong("endMs", state.endMs)
            .putBoolean("countdown", state.countdown)
            .putInt("elapsedSeconds", state.elapsedSeconds)
            .putString("pauseLabel", state.pauseLabel)
            .putString("resumeLabel", state.resumeLabel)
            .putString("finishLabel", state.finishLabel)
            .putString("channelName", state.channelName)
            .putString("channelDescription", state.channelDescription)
            .putBoolean("canPause", state.canPause)
            .apply()
    }

    private fun clearState(context: Context) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
    }

    // -------------------------------------------------------------------------
    // 下发 / 撤销
    // -------------------------------------------------------------------------

    /** Dart 推送最新状态：没有计时就撤掉通知 */
    fun apply(context: Context, state: Snapshot?) {
        if (state == null) {
            clear(context)
            return
        }
        saveState(context, state)
        ensureChannel(context, state)
        val app = context.applicationContext
        if (state.status == "running") {
            // 应用在前台时由用户点开始，属于允许启动前台服务的场景
            startService(app, ACTION_UPDATE, foreground = true)
        } else {
            // 暂停：通知留着，但不再占用前台服务（省电，也不触发 FGS 时长限制）
            startService(app, ACTION_UPDATE, foreground = false)
        }
    }

    fun clear(context: Context) {
        val app = context.applicationContext
        clearState(app)
        try {
            startService(app, ACTION_CLEAR, foreground = false)
        } catch (_: Exception) {
            // 服务起不来就直接把通知摘掉
        }
        val manager = app.getSystemService(NotificationManager::class.java)
        manager?.cancel(NOTIFICATION_ID)
    }

    private fun startService(context: Context, action: String, foreground: Boolean) {
        val intent = Intent(context, FocusTimerService::class.java).setAction(action)
        try {
            if (foreground && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        } catch (_: Exception) {
            // Android 12+ 后台禁止启动前台服务；此时退回「只更新通知」，
            // 由下一次回到应用时再补一次前台服务。
            val snapshot = readState(context) ?: return
            val manager = context.getSystemService(NotificationManager::class.java)
            val notification = build(context, snapshot) ?: return
            try {
                manager?.notify(NOTIFICATION_ID, notification)
            } catch (_: Exception) {
            }
        }
    }

    // -------------------------------------------------------------------------
    // 通知
    // -------------------------------------------------------------------------

    private fun ensureChannel(context: Context, state: Snapshot) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        val channel = NotificationChannel(
            CHANNEL_ID,
            state.channelName,
            // LOW：不出声、不弹横幅，只在状态栏挂一条
            NotificationManager.IMPORTANCE_LOW
        )
        channel.description = state.channelDescription
        channel.setShowBadge(false)
        channel.enableLights(false)
        channel.enableVibration(false)
        manager.createNotificationChannel(channel)
    }

    fun build(context: Context, state: Snapshot): Notification? {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val running = state.status == "running"
        builder
            .setSmallIcon(R.drawable.ic_stat_focus)
            .setContentTitle(state.title)
            .setContentText(state.text)
            .setStyle(Notification.BigTextStyle().bigText(state.bigText))
            .setOngoing(running)
            .setAutoCancel(false)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setCategory(Notification.CATEGORY_STOPWATCH)
            .setContentIntent(openIntent(context))

        if (running) {
            builder.setUsesChronometer(true)
            if (state.countdown && state.endMs > 0L) {
                // 系统自己倒数，不依赖 Dart 每秒刷新
                builder.setWhen(state.endMs)
                builder.setChronometerCountDown(true)
            } else {
                builder.setWhen(if (state.startMs > 0L) state.startMs else System.currentTimeMillis())
            }
            if (state.canPause) {
                builder.addAction(action(context, ACTION_PAUSE, state.pauseLabel, 1))
            }
        } else {
            builder.addAction(action(context, ACTION_RESUME, state.resumeLabel, 2))
        }
        builder.addAction(action(context, ACTION_FINISH, state.finishLabel, 3))
        return builder.build()
    }

    private fun openIntent(context: Context): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra(MainActivity.EXTRA_TIMER_ACTION, "openTimer")
        }
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun action(
        context: Context,
        action: String,
        label: String,
        requestCode: Int
    ): Notification.Action {
        val intent = Intent(context, FocusTimerService::class.java).setAction(action)
        val pending = PendingIntent.getService(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        return Notification.Action.Builder(null, label, pending).build()
    }

    // -------------------------------------------------------------------------
    // 权限
    // -------------------------------------------------------------------------

    fun notificationsEnabled(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            val granted = context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
                PackageManager.PERMISSION_GRANTED
            if (!granted) {
                return false
            }
        }
        val manager = context.getSystemService(NotificationManager::class.java)
        // 用户可能在系统设置里整体关掉本应用的通知
        return manager?.areNotificationsEnabled() ?: true
    }

    private fun requestPermission(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return
        }
        val host = activity ?: return
        host.requestPermissions(
            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
            MainActivity.REQUEST_NOTIFICATION_PERMISSION
        )
    }

    private fun openNotificationSettings(context: Context) {
        try {
            val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
                putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        } catch (_: Exception) {
            try {
                val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                    data = Uri.fromParts("package", context.packageName, null)
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                context.startActivity(fallback)
            } catch (_: Exception) {
            }
        }
    }
}

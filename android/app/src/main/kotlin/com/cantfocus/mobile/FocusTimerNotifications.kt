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
import android.util.Log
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
        // 启动时完成一次渠道迁移，避免旧版 DEFAULT 渠道留到第一次提醒才处理。
        FocusNotifications.ensureChannels(host)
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
                "consumePendingPlanId" -> {
                    val pending = MainActivity.pendingPlanId
                    MainActivity.pendingPlanId = null
                    result.success(pending)
                }
                // ---- V1.1.0：计时结束与计划提醒 ----
                "showTimerEnd" -> {
                    val args = call.arguments as? Map<*, *>
                    val title = args?.get("title") as? String ?: "计时结束"
                    val text = args?.get("text") as? String ?: ""
                    val bigText = args?.get("bigText") as? String ?: text
                    // Dart 自然到点（应用在前台、ticker 正常跑）：
                    // 直接发通知，震动与声音交给通知渠道
                    Log.i("FocusFlow", "showTimerEnd(Dart) title=$title")
                    FocusNotifications.postTimerEnd(
                        host,
                        title,
                        text,
                        bigText
                    )
                    result.success(true)
                }
                "scheduleTimerEnd" -> {
                    val args = call.arguments as? Map<*, *>
                    val at = (args?.get("at") as? Number)?.toLong() ?: 0L
                    if (at <= 0L) {
                        FocusAlarms.cancelTimerEnd(host)
                    } else {
                        FocusAlarms.scheduleTimerEnd(
                            host,
                            at,
                            args?.get("title") as? String ?: "计时结束",
                            args?.get("text") as? String ?: "",
                            args?.get("bigText") as? String ?: ""
                        )
                    }
                    result.success(true)
                }
                "cancelTimerEnd" -> {
                    // 只撤「已经排上的到点闹钟」，**不能**顺手 cancel 已发出的完成通知。
                    //
                    // 到点之后 Dart 侧会立刻推一次状态同步（`_push`），那条同步必然
                    // 走到这里：状态已经是 finished，方法名的字面意思很容易让人把
                    // 「通知」也一起撤掉。V1.1.0 就是这么写的，结果是完成通知发出后
                    // 不到 1 秒就被自己杀掉——用户只摸到震动，通知栏什么都没有。
                    // 清掉旧通知只在「开始新一轮计时」时做，见下面的 dismissTimerEnd。
                    FocusAlarms.cancelTimerEnd(host)
                    result.success(true)
                }
                "dismissTimerEnd" -> {
                    // 上一轮留下的「到点」通知，在新一轮开始时才清掉
                    FocusNotifications.cancelTimerEnd(host)
                    result.success(true)
                }
                "schedulePlanReminder" -> {
                    val args = call.arguments as? Map<*, *>
                    val id = (args?.get("id") as? Number)?.toInt() ?: 0
                    val at = (args?.get("at") as? Number)?.toLong() ?: 0L
                    if (id != 0 && at > 0L) {
                        FocusAlarms.schedulePlanReminder(
                            host,
                            id,
                            at,
                            args?.get("title") as? String ?: "计划提醒",
                            args?.get("text") as? String ?: "",
                            args?.get("bigText") as? String ?: "",
                            args?.get("planId") as? String ?: ""
                        )
                    }
                    result.success(true)
                }
                "cancelPlanReminder" -> {
                    val args = call.arguments as? Map<*, *>
                    val id = (args?.get("id") as? Number)?.toInt() ?: 0
                    if (id != 0) {
                        FocusAlarms.cancelPlanReminder(host, id)
                    }
                    result.success(true)
                }
                "cancelAllPlanReminders" -> {
                    FocusAlarms.cancelAllPlanReminders(host)
                    result.success(true)
                }
                "exactAlarmStatus" -> result.success(FocusAlarms.canScheduleExact(host))
                "openExactAlarmSettings" -> {
                    openExactAlarmSettings(host)
                    result.success(true)
                }
                "channelImportance" -> {
                    val args = call.arguments as? Map<*, *>
                    val channelId = args?.get("channelId") as? String ?: ""
                    result.success(FocusNotifications.channelImportance(host, channelId))
                }
                "vibrationStatus" -> result.success(false)
                "setVibration" -> {
                    // 震动功能已移除：通道方法保留为空实现，
                    // 老版本 Dart 代码调用时不会抛 MissingPluginException。
                    result.success(false)
                }
                "ensureChannels" -> {
                    FocusNotifications.ensureChannels(host)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun detach() {
        channel = null
        activity = null
    }

    /**
     * 把原生侧的事件回传给 Dart（闹钟到点、计划提醒）。
     *
     * 引擎不在时静默跳过：通知已经由通知栏负责，应用下次打开时会从
     * 数据库重新算出正确状态，不需要把事件排队。
     */
    fun notifyEvent(method: String, args: Any?) {
        try {
            channel?.invokeMethod(method, args)
        } catch (_: Exception) {
            // 引擎已销毁
        }
    }

    /** 跳到「精确闹钟」授权页（Android 12+ 才有单独入口） */
    private fun openExactAlarmSettings(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            openNotificationSettings(context)
            return
        }
        try {
            val intent = Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM).apply {
                data = Uri.fromParts("package", context.packageName, null)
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
                // 某些 ROM 没有这个页面：忽略，提醒仍会按不精确方式触发
            }
        }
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
            "openPlan" -> "openPlan"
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
        // 前台服务通知必须先 stopService → onDestroy → stopForeground(true) 才能撤掉
        try {
            app.stopService(Intent(app, FocusTimerService::class.java))
        } catch (_: Exception) {
        }
        try {
            startService(app, ACTION_CLEAR, foreground = false)
        } catch (_: Exception) {
        }
        try {
            val manager = app.getSystemService(NotificationManager::class.java)
            manager?.cancel(NOTIFICATION_ID)
        } catch (_: Exception) {
        }
    }

    /**
     * 计时到点的统一收尾：撤常驻通知 + 发完成通知 + 通知 Dart。
     *
     * 服务内 Handler、系统闹钟两条路径都走这里，保证行为一致：
     * 1. 清掉本地快照，服务重启不会再把负数计时挂回来；
     * 2. 撤掉常驻计时通知——它是前台服务通知，`manager.cancel()` 撤不动，
     *    必须 `stopService()` 触发 `onDestroy` → `stopForeground(true)`；
     * 3. 发一条基本的完成通知（震动与声音由通知渠道执行，应用不再自己调马达）；
     * 4. 把事件回传 Dart，应用在前台时还能弹应用内提示。
     */
    fun handleTimerEnd(
        context: Context,
        title: String,
        text: String,
        bigText: String
    ) {
        val app = context.applicationContext
        Log.i("FocusFlow", "handleTimerEnd title=$title")
        clearState(app)
        // 先停服务：onDestroy 里会 stopForeground(true) 撤掉前台通知
        try {
            app.stopService(Intent(app, FocusTimerService::class.java))
        } catch (_: Exception) {
        }
        // 再发 ACTION_CLEAR 兜底（stopService 失败时服务自行收尾）
        try {
            startService(app, ACTION_CLEAR, foreground = false)
        } catch (_: Exception) {
        }
        // 最后直接 cancel 一次（部分 ROM 上 stopForeground 后仍需显式 cancel）
        try {
            val manager = app.getSystemService(NotificationManager::class.java)
            manager?.cancel(NOTIFICATION_ID)
        } catch (_: Exception) {
        }
        FocusAlarms.cancelTimerEnd(app)
        FocusNotifications.postTimerEnd(app, title, text, bigText)
        notifyEvent(
            "onTimerEnded",
            mapOf("title" to title, "text" to text, "bigText" to bigText)
        )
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

    fun isExpired(state: Snapshot, now: Long = System.currentTimeMillis()): Boolean =
        state.status == "running" && state.countdown && state.endMs > 0L && state.endMs <= now

    fun build(context: Context, state: Snapshot): Notification? {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        val running = state.status == "running"
        val expired = isExpired(state)
        val now = System.currentTimeMillis()
        builder
            .setSmallIcon(R.drawable.ic_stat_focus)
            .setContentTitle(state.title)
            .setContentText(if (expired) "00:00" else state.text)
            .setStyle(
                Notification.BigTextStyle().bigText(
                    if (expired) "00:00" else state.bigText
                )
            )
            .setOngoing(running && !expired)
            .setAutoCancel(false)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setCategory(Notification.CATEGORY_STOPWATCH)
            .setContentIntent(openIntent(context))

        if (running && !expired) {
            builder.setUsesChronometer(true)
            if (state.countdown) {
                // 系统自己倒数，不依赖 Dart 每秒刷新
                builder.setWhen(state.endMs)
                builder.setChronometerCountDown(true)
            } else {
                builder.setWhen(if (state.startMs > 0L) state.startMs else now)
            }
            if (state.canPause) {
                builder.addAction(action(context, ACTION_PAUSE, state.pauseLabel, 1))
            }
        } else if (!running) {
            builder.addAction(action(context, ACTION_RESUME, state.resumeLabel, 2))
        }
        // 已到点但 Dart 还没回推完成状态时，不再显示「暂停 / 继续」，
        // 避免用户看到一条还在跑的负数计时。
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

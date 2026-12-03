package com.cantfocus.mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.os.Build
import android.util.Log

/**
 * 通知渠道与「重要事件」通知的构建。
 *
 * 渠道分成四条，互不影响：
 * - `focus_timer_ongoing`：计时进行中的常驻通知，LOW，不出声、不弹横幅。
 *   它每秒都在作用域里，一旦调高重要性就会变成骚扰。
 * - `focus_timer_end_v2`：倒计时 / 番茄钟阶段结束，发出一条基本通知。
 * - `plan_reminder_v2` / `plan_reminder_quiet`：计划提醒，分前后台两条。
 *
 * 渠道的重要性一旦创建就不能由应用修改，所以「前台 / 后台」必须用两条
 * 独立的渠道来表达，而不是事后调 importance。
 *
 * 提醒方式（V1.1.0 最终策略）：**不依赖悬浮横幅、也不震动**。各厂商 ROM 对
 * Heads-up 的限制差异太大（渠道重要性被锁、横幅开关默认关、悬浮窗权限），
 * 追横幅永远追不完；振动这条路也试过两种实现：应用直接调 Vibrator 在静音 /
 * 省电场景会被系统丢弃（实测三次到点只震一次），走渠道震动又没法用应用内开关
 * 关掉。所以到点反馈只保留一层，全品牌一致：
 *
 * - **通知栏基本通知**：出声由渠道决定，落在通知栏留记录，用户想看时随时能翻到；
 *   渠道显式关闭震动，避免 ROM 用默认震动补一刀。
 *
 * V1.1.0 早期版本创建的高重要性渠道在部分厂商 ROM（华为 / 小米 / OPPO 等）上
 * 实际落成了 DEFAULT，Android 又不允许应用原地提升已有渠道。这里使用带版本
 * 后缀的新渠道完成一次性迁移；之后再创建同名渠道不会覆盖用户在系统设置里的选择。
 */
object FocusNotifications {

    /** 统一日志标签：`adb logcat -s FocusFlow` 就能看到到点链路的每一步 */
    private const val TAG = "FocusFlow"

    const val CHANNEL_TIMER_END = "focus_timer_end_v6"
    const val CHANNEL_PLAN = "plan_reminder_v3"
    const val CHANNEL_PLAN_QUIET = "plan_reminder_quiet"

    private const val LEGACY_CHANNEL_TIMER_END = "focus_timer_end"
    private const val LEGACY_CHANNEL_TIMER_END_V2 = "focus_timer_end_v2"
    private const val LEGACY_CHANNEL_TIMER_END_V3 = "focus_timer_end_v3"
    private const val LEGACY_CHANNEL_TIMER_END_V4 = "focus_timer_end_v4"
    private const val LEGACY_CHANNEL_TIMER_END_V4_CALM = "focus_timer_end_v4_calm"
    private const val LEGACY_CHANNEL_TIMER_END_V5 = "focus_timer_end_v5"
    private const val LEGACY_CHANNEL_TIMER_END_QUIET = "focus_timer_end_quiet"
    private const val LEGACY_CHANNEL_PLAN = "plan_reminder"
    private const val LEGACY_CHANNEL_PLAN_V2 = "plan_reminder_v2"
    private const val LEGACY_CHANNEL_PLAN_CALM = "plan_reminder_calm"

    /** 计时结束通知固定 id：同一时刻只可能有一次结束事件 */
    const val ID_TIMER_END = 4201

    /**
     * 上一次「到点通知」的投递时间与标题。
     *
     * 一次到点会从三条路径同时挤进来（服务内 Handler、系统闹钟、Dart 前台到点），
     * 它们用的是同一个通知 id，但真实投递了三次。各家 ROM 的通知频次管控
     * （华为的 post_frequency、MIUI 的重复通知折叠）都对这种连发很敏感，
     * 所以这里做一次合并：1.5 秒内同标题只投一次。
     */
    private var lastTimerEndPostMs = 0L
    private var lastTimerEndTitle = ""

    /** 渠道生效值只打一次日志 */
    private var channelsLogged = false

    /** 计划提醒 id 基数：每个计划实例一个稳定 id，互不覆盖 */
    private const val ID_PLAN_BASE = 5000

    fun planNotificationId(reminderId: Int): Int =
        ID_PLAN_BASE + (reminderId and 0x3FFF)

    // -------------------------------------------------------------------------
    // 渠道
    // -------------------------------------------------------------------------

    /**
     * 创建（或确认）全部渠道。
     *
     * 重复调用是安全的：已存在的渠道不会被覆盖，用户在系统设置里改过的
     * 声音 / 横幅 / 重要性会原样保留——这正是我们要尊重的。
     */
    fun ensureChannels(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return
        }
        val manager = context.getSystemService(NotificationManager::class.java) ?: return

        val soundUri = RingtoneManager.getDefaultUri(RingtoneManager.TYPE_NOTIFICATION)
        val soundAttrs = AudioAttributes.Builder()
            .setUsage(AudioAttributes.USAGE_NOTIFICATION_EVENT)
            .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
            .build()

        // 到点渠道：显式关闭震动。
        //
        // 震动这条路试过两种实现都不成立：应用直接调 Vibrator 在静音 / 省电场景
        // 会被系统丢弃（实测三次到点只震一次），渠道震动又没法用应用内开关关掉。
        // 所以渠道不震，只保证「通知一定在」这一件事。
        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_TIMER_END,
                "计时结束提醒",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "倒计时或番茄钟阶段结束时弹出提醒"
                enableVibration(false)
                vibrationPattern = null
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(soundUri, soundAttrs)
            }
        )

        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_PLAN,
                "计划提醒",
                NotificationManager.IMPORTANCE_HIGH
            ).apply {
                description = "计划开始前与到期时的提醒"
                enableVibration(false)
                vibrationPattern = null
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
                setSound(soundUri, soundAttrs)
            }
        )

        manager.createNotificationChannel(
            NotificationChannel(
                CHANNEL_PLAN_QUIET,
                "计划提醒（应用内提示）",
                NotificationManager.IMPORTANCE_LOW
            ).apply {
                description = "应用在前台时的计划提醒，只在通知栏留一条记录"
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = Notification.VISIBILITY_PUBLIC
            }
        )

        // 老渠道可能已被系统或用户改成 DEFAULT，原地创建不会提升重要性。
        // v6 渠道建好后移除旧入口，避免设置页出现几套同名提醒
        // （v4 / v4_calm 是带震动的那版，必须一起删掉）。
        manager.deleteNotificationChannel(LEGACY_CHANNEL_TIMER_END)
        manager.deleteNotificationChannel(LEGACY_CHANNEL_TIMER_END_V2)
        manager.deleteNotificationChannel(LEGACY_CHANNEL_TIMER_END_V3)
        manager.deleteNotificationChannel(LEGACY_CHANNEL_TIMER_END_V4)
        manager.deleteNotificationChannel(LEGACY_CHANNEL_TIMER_END_V4_CALM)
        manager.deleteNotificationChannel(LEGACY_CHANNEL_TIMER_END_V5)
        manager.deleteNotificationChannel(LEGACY_CHANNEL_TIMER_END_QUIET)
        manager.deleteNotificationChannel(LEGACY_CHANNEL_PLAN)
        manager.deleteNotificationChannel(LEGACY_CHANNEL_PLAN_V2)
        manager.deleteNotificationChannel(LEGACY_CHANNEL_PLAN_CALM)

        // 记下系统实际生效的重要性：部分厂商 ROM 会把 HIGH 悄悄落成 DEFAULT，
        // 装上之后 `adb logcat -s FocusFlow` 一眼就能看出渠道真实生效值。
        // 每个进程只打一次，别把日志刷满。
        if (!channelsLogged) {
            channelsLogged = true
            Log.i(
                TAG,
                "channels ready: ${CHANNEL_TIMER_END}=${channelImportance(context, CHANNEL_TIMER_END)} " +
                    "${CHANNEL_PLAN}=${channelImportance(context, CHANNEL_PLAN)}"
            )
        }
    }

    /** 读取某个渠道当前的重要性；渠道不存在返回 -1（测试与设置页诊断用） */
    fun channelImportance(context: Context, channelId: String): Int {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
            return -1
        }
        val manager = context.getSystemService(NotificationManager::class.java) ?: return -1
        return manager.getNotificationChannel(channelId)?.importance ?: -1
    }

    // -------------------------------------------------------------------------
    // 计时结束
    // -------------------------------------------------------------------------

    /**
     * 到点发一条基本通知：标题 + 摘要，点开进计时页。
     *
     * 不挂 fullScreenIntent、不抢 CATEGORY_ALARM——横幅能不能弹出来
     * 完全由厂商 ROM 与用户设置决定，应用不强求。到点**不震动**：
     * 应用直接驱动马达在静音 / 省电场景会被系统丢弃，渠道震动又关不掉，
     * 所以只保证「通知一定在」这一件事。
     *
     * 这条通知发出去之后**只能由用户（点开 / 划掉）或新一轮计时清掉**，
     * 任何状态同步都不许顺手撤它：`adb shell dumpsys notification` 里
     * 出现过「4201 只活了几百毫秒」的事故，就是被 cancelTimerEnd 误杀的。
     */
    fun postTimerEnd(
        context: Context,
        title: String,
        text: String,
        bigText: String
    ) {
        val now = System.currentTimeMillis()
        if (title == lastTimerEndTitle && now - lastTimerEndPostMs < 1500L) {
            // 同一次到点的第二、第三条路径：已经投过了，不再重复发
            Log.i(TAG, "postTimerEnd skipped (duplicate within 1.5s)")
            return
        }
        lastTimerEndPostMs = now
        lastTimerEndTitle = title
        ensureChannels(context)
        val channelId = CHANNEL_TIMER_END
        val notification = builder(context, channelId, quiet = false)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(bigText))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setAutoCancel(true)
            .setContentIntent(openIntent(context, "openTimer"))
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .build()
        notify(context, ID_TIMER_END, notification)
        Log.i(TAG, "postTimerEnd id=$ID_TIMER_END channel=$channelId")
    }

    /** 撤掉已经发到通知栏的「到点」通知（开始新一轮计时时用） */
    fun cancelTimerEnd(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.cancel(ID_TIMER_END)
        Log.i(TAG, "dismissTimerEnd id=$ID_TIMER_END")
    }

    // -------------------------------------------------------------------------
    // 计划提醒
    // -------------------------------------------------------------------------

    fun postPlanReminder(
        context: Context,
        reminderId: Int,
        title: String,
        text: String,
        bigText: String,
        planId: String,
        foreground: Boolean
    ) {
        ensureChannels(context)
        // 前台 / 后台的静默差异保持原样；震动已整体移除，两条渠道都不震
        val channelId = if (foreground) CHANNEL_PLAN_QUIET else CHANNEL_PLAN
        val notification = builder(context, channelId, foreground)
            .setContentTitle(title)
            .setContentText(text)
            .setStyle(Notification.BigTextStyle().bigText(bigText))
            .setCategory(Notification.CATEGORY_REMINDER)
            .setAutoCancel(true)
            .setContentIntent(openIntent(context, "openPlan", planId))
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .build()
        notify(context, planNotificationId(reminderId), notification)
    }

    fun cancelPlanReminder(context: Context, reminderId: Int) {
        val manager = context.getSystemService(NotificationManager::class.java) ?: return
        manager.cancel(planNotificationId(reminderId))
    }

    // -------------------------------------------------------------------------

    private fun builder(
        context: Context,
        channelId: String,
        quiet: Boolean
    ): Notification.Builder {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
        }
        builder
            .setSmallIcon(R.drawable.ic_stat_focus)
            .setShowWhen(true)
            .setWhen(System.currentTimeMillis())
            // 只响一次：同一事件重复投递不会变成连击
            .setOnlyAlertOnce(true)
        if (quiet) {
            @Suppress("DEPRECATION")
            builder.setPriority(Notification.PRIORITY_LOW)
        } else {
            @Suppress("DEPRECATION")
            builder.setPriority(Notification.PRIORITY_HIGH)
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                // Android 8 以下没有渠道，声音只能靠 defaults 表达；震动已整体移除
                @Suppress("DEPRECATION")
                builder.setDefaults(Notification.DEFAULT_SOUND)
            }
        }
        return builder
    }

    private fun notify(context: Context, id: Int, notification: Notification) {
        try {
            val manager = context.getSystemService(NotificationManager::class.java) ?: return
            manager.notify(id, notification)
        } catch (_: Exception) {
            // 权限被关 / 渠道被禁用时最坏是没有通知，不能影响主流程
        }
    }

    private fun openIntent(
        context: Context,
        action: String,
        planId: String? = null
    ): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra(MainActivity.EXTRA_TIMER_ACTION, action)
            if (planId != null) {
                putExtra(MainActivity.EXTRA_PLAN_ID, planId)
            }
        }
        return PendingIntent.getActivity(
            context,
            action.hashCode() + (planId?.hashCode() ?: 0),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }
}

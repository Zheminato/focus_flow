package com.cantfocus.mobile

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.util.Log
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * 桌面小组件的渲染与状态接收。
 *
 * 关键取舍：
 * - **不做第二套计时**：组件只显示 Dart 推来的状态与两个绝对时间戳，
 *   真正的计时与结算仍归 `TimerController`；
 * - **不每秒刷新**：走时交给系统 Chronometer（`setChronometer`），
 *   应用进程不在时也能自己跳秒，`updatePeriodMillis = 0` 不申请周期唤醒；
 * - **多实例**：每次更新遍历该类组件的全部 widgetId，桌面放几个都一致。
 *
 * 踩过的坑（必须记住）：状态原来按 key 逐个存进 SharedPreferences，
 * Dart 的 `int` 走 StandardMessageCodec 时，能塞进 32 位的会编成 `Integer`，
 * 超出才编成 `Long`。空闲时 `startMs` 正好是 0 → 存成 Integer，原生这边用
 * `getLong` 读 → `ClassCastException`。这个异常发生在 `onUpdate` 里，
 * 是 receiver 的进程级崩溃：桌面端只会一直显示 initialLayout 的兜底文案，
 * 而应用侧 MethodChannel 的异常又被 Dart 吞掉，看起来就像「组件不刷新」。
 * 现在整份状态序列化成一条 JSON 再存，读的时候按字段名显式取值，不再猜类型。
 */
object FocusWidgets {

    const val CHANNEL = "focus_flow/widget"
    private const val PREFS = "focus_flow_widget"
    private const val KEY_STATE = "state_json"
    private const val TAG = "FocusWidgets"

    const val ACTION_PRIMARY = "com.cantfocus.mobile.WIDGET_PRIMARY"
    const val ACTION_OPEN = "com.cantfocus.mobile.WIDGET_OPEN"
    const val ACTION_REFRESH = "com.cantfocus.mobile.WIDGET_REFRESH"

    /** 三种组件共用一个状态，渲染方式不同，用这个区分（原来是 Boolean） */
    enum class Kind { TIMER, OVERVIEW, PLANS }

    private var host: MainActivity? = null

    /** Dart 推来的一份状态。缺字段就用兜底值，解析失败也不抛。 */
    internal data class WidgetState(
        val status: String = "idle",
        val hasTimer: Boolean = false,
        val title: String? = null,
        val statusText: String? = null,
        val clockText: String? = null,
        val countdown: Boolean = false,
        val startMs: Long = 0L,
        val endMs: Long = 0L,
        val primaryLabel: String? = null,
        val openGlyph: String? = null,
        val todayLabel: String? = null,
        val todayValue: String? = null,
        val goalText: String? = null,
        val goalPercent: Int = 0,
        val plansTitle: String? = null,
        val plansCount: String? = null,
        val plansProgress: Int = 0,
        val planTime1: String? = null,
        val planTime2: String? = null,
        val planTime3: String? = null,
        val planLine1: String? = null,
        val planLine2: String? = null,
        val planLine3: String? = null,
        /** 非空表示走空状态（今天没安排 / 都做完了），此时不显示计划行 */
        val plansEmptyText: String? = null,
        val plansEmptyHint: String? = null,
        val plansFooter: String? = null,
        val dark: Boolean = false,
    ) {
        val running: Boolean get() = status == "running"

        companion object {
            fun parse(raw: String?): WidgetState {
                if (raw.isNullOrBlank()) {
                    return WidgetState()
                }
                return try {
                    val json = JSONObject(raw)
                    WidgetState(
                        status = json.optString("status", "idle"),
                        hasTimer = json.optBoolean("hasTimer", false),
                        title = json.text("title"),
                        statusText = json.text("statusText"),
                        clockText = json.text("clockText"),
                        countdown = json.optBoolean("countdown", false),
                        startMs = json.optLong("startMs", 0L),
                        endMs = json.optLong("endMs", 0L),
                        primaryLabel = json.text("primaryLabel"),
                        openGlyph = json.text("openGlyph"),
                        todayLabel = json.text("todayLabel"),
                        todayValue = json.text("todayValue"),
                        goalText = json.text("goalText"),
                        goalPercent = json.optInt("goalPercent", 0).coerceIn(0, 100),
                        plansTitle = json.text("plansTitle"),
                        plansCount = json.text("plansCount"),
                        plansProgress = json.optInt("plansProgress", 0).coerceIn(0, 100),
                        planTime1 = json.text("planTime1"),
                        planTime2 = json.text("planTime2"),
                        planTime3 = json.text("planTime3"),
                        planLine1 = json.text("planLine1"),
                        planLine2 = json.text("planLine2"),
                        planLine3 = json.text("planLine3"),
                        plansEmptyText = json.text("plansEmptyText"),
                        plansEmptyHint = json.text("plansEmptyHint"),
                        plansFooter = json.text("plansFooter"),
                        dark = json.optBoolean("dark", false),
                    )
                } catch (e: Exception) {
                    // 格式不认识就退回兜底：宁可显示「还没有在计时」，也不能崩
                    Log.w(TAG, "状态解析失败，使用兜底文案", e)
                    WidgetState()
                }
            }

            /** 空字符串也当作「没有」，交给 XML / 资源兜底 */
            private fun JSONObject.text(key: String): String? =
                optString(key, "").takeIf { it.isNotEmpty() }
        }
    }

    fun bind(engine: io.flutter.embedding.engine.FlutterEngine, activity: MainActivity) {
        host = activity
        MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "sync" -> {
                        val args = call.arguments as? Map<*, *>
                        if (args == null) {
                            result.success(false)
                        } else {
                            val ok = try {
                                writeState(activity, args)
                                updateAll(activity)
                                true
                            } catch (e: Exception) {
                                // 不让一次失败掀掉整个通道：Dart 侧最多是这次没刷新
                                Log.e(TAG, "组件状态同步失败", e)
                                false
                            }
                            result.success(ok)
                        }
                    }
                    "refresh" -> {
                        updateAll(activity)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // -------------------------------------------------------------------------
    // 状态
    // -------------------------------------------------------------------------

    private fun writeState(context: Context, args: Map<*, *>) {
        val json = JSONObject()
        for ((key, value) in args) {
            val name = key as? String ?: continue
            if (value == null) {
                continue
            }
            json.put(name, value)
        }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_STATE, json.toString())
            .apply()
    }

    internal fun stateOf(prefs: android.content.SharedPreferences): WidgetState =
        WidgetState.parse(prefs.getString(KEY_STATE, null))

    private fun state(context: Context): WidgetState =
        stateOf(context.getSharedPreferences(PREFS, Context.MODE_PRIVATE))

    // -------------------------------------------------------------------------
    // 更新
    // -------------------------------------------------------------------------

    fun updateAll(context: Context) {
        val manager = AppWidgetManager.getInstance(context)
        updateTimerWidgets(context, manager)
        updateOverviewWidgets(context, manager)
        updatePlansWidgets(context, manager)
    }

    fun updateTimerWidgets(context: Context, manager: AppWidgetManager) {
        val ids = manager.getAppWidgetIds(
            ComponentName(context, TimerWidgetProvider::class.java)
        )
        update(context, manager, ids, Kind.TIMER)
    }

    fun updateOverviewWidgets(context: Context, manager: AppWidgetManager) {
        val ids = manager.getAppWidgetIds(
            ComponentName(context, OverviewWidgetProvider::class.java)
        )
        update(context, manager, ids, Kind.OVERVIEW)
    }

    fun updatePlansWidgets(context: Context, manager: AppWidgetManager) {
        val ids = manager.getAppWidgetIds(
            ComponentName(context, PlansWidgetProvider::class.java)
        )
        update(context, manager, ids, Kind.PLANS)
    }

    fun update(
        context: Context,
        manager: AppWidgetManager,
        ids: IntArray,
        kind: Kind
    ) {
        if (ids.isEmpty()) {
            return
        }
        val views = try {
            val state = state(context)
            when (kind) {
                Kind.TIMER -> buildTimer(context, state)
                Kind.OVERVIEW -> buildOverview(context, state)
                Kind.PLANS -> buildPlans(context, state)
            }
        } catch (e: Exception) {
            // 组件是次要展示，画不出来也不能连累桌面（provider 里抛异常会直接崩进程）
            Log.e(TAG, "组件布局构建失败", e)
            return
        }
        for (id in ids) {
            try {
                manager.updateAppWidget(id, views)
            } catch (e: Exception) {
                Log.e(TAG, "更新组件 $id 失败", e)
            }
        }
    }

    internal fun buildTimer(context: Context, s: WidgetState): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_timer_small)
        applyBackground(views, s.dark)
        val main = textColor(s.dark)
        val sub = subTextColor(s.dark)

        // 兜底文案与 XML 里的一致：应用还没推过状态时，桌面上也得有个能看懂的样子，
        // 而不是一片空白加两个空胶囊。
        views.setTextViewText(
            R.id.widget_title,
            s.title ?: context.getString(R.string.widget_default_title)
        )
        views.setTextColor(R.id.widget_title, main)
        views.setTextViewText(
            R.id.widget_status,
            s.statusText ?: context.getString(R.string.widget_default_status)
        )
        views.setTextColor(R.id.widget_status, sub)

        applyClock(
            views = views,
            clockId = R.id.widget_clock,
            textId = R.id.widget_clock_text,
            state = s,
            staticText = s.clockText ?: context.getString(R.string.widget_default_clock),
            color = main,
            sizeSp = 30f
        )

        views.setTextViewText(
            R.id.widget_primary,
            s.primaryLabel ?: context.getString(R.string.widget_default_action)
        )
        views.setTextColor(R.id.widget_primary, main)
        views.setOnClickPendingIntent(
            R.id.widget_primary,
            primaryIntent(context, s)
        )
        views.setTextViewText(
            R.id.widget_open,
            s.openGlyph ?: context.getString(R.string.widget_open_glyph)
        )
        views.setTextColor(R.id.widget_open, main)
        views.setOnClickPendingIntent(R.id.widget_open, openIntent(context, timer = true))
        views.setOnClickPendingIntent(R.id.widget_root, openIntent(context, timer = true))
        return views
    }

    internal fun buildOverview(context: Context, s: WidgetState): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_overview_medium)
        applyBackground(views, s.dark)
        val main = textColor(s.dark)
        val sub = subTextColor(s.dark)

        views.setTextViewText(
            R.id.widget_today_label,
            s.todayLabel ?: context.getString(R.string.widget_today_label)
        )
        views.setTextColor(R.id.widget_today_label, sub)
        views.setTextViewText(
            R.id.widget_today_value,
            s.todayValue ?: context.getString(R.string.widget_default_today_value)
        )
        views.setTextColor(R.id.widget_today_value, main)
        views.setTextViewText(
            R.id.widget_goal_text,
            s.goalText ?: context.getString(R.string.widget_default_goal)
        )
        views.setTextColor(R.id.widget_goal_text, sub)
        views.setProgressBar(R.id.widget_goal_bar, 100, s.goalPercent, false)

        views.setTextViewText(
            R.id.widget_timer_title,
            s.title ?: context.getString(R.string.widget_default_title)
        )
        views.setTextColor(R.id.widget_timer_title, main)
        views.setTextViewText(
            R.id.widget_timer_status,
            s.statusText ?: context.getString(R.string.widget_default_status)
        )
        views.setTextColor(R.id.widget_timer_status, sub)

        applyClock(
            views = views,
            clockId = R.id.widget_timer_clock,
            textId = R.id.widget_timer_clock_text,
            state = s,
            staticText = s.clockText ?: context.getString(R.string.widget_default_clock),
            color = main,
            sizeSp = 26f
        )

        views.setTextViewText(
            R.id.widget_primary,
            s.primaryLabel ?: context.getString(R.string.widget_default_action)
        )
        views.setTextColor(R.id.widget_primary, main)
        views.setOnClickPendingIntent(
            R.id.widget_primary,
            primaryIntent(context, s)
        )
        views.setTextViewText(
            R.id.widget_open,
            s.openGlyph ?: context.getString(R.string.widget_open_glyph)
        )
        views.setTextColor(R.id.widget_open, main)
        views.setOnClickPendingIntent(R.id.widget_open, openIntent(context, timer = false))
        views.setOnClickPendingIntent(R.id.widget_root, openIntent(context, timer = false))
        return views
    }

    /**
     * 今日计划：标题行「今日计划 2/5」+ 最多三行「09:30 写方案」。
     *
     * 三行里**只放还没做完的**，做完了的只体现在右上角的计数里。
     * 一行都没有时第 1 行显示兜底文案并改成次要色，第 2、3 行隐藏，
     * 这样组件的空状态也像一张有内容的卡，而不是三行空白。
     */
    internal fun buildPlans(context: Context, s: WidgetState): RemoteViews {
        val views = RemoteViews(context.packageName, R.layout.widget_plans_medium)
        // 计划组件用的是暖米色底，不能走 applyBackground（那是另外两个组件的纯白/炭黑底）
        views.setInt(
            R.id.widget_plans_root,
            "setBackgroundResource",
            if (s.dark) R.drawable.widget_bg_plans_dark else R.drawable.widget_bg_plans_light
        )
        val main = textColor(s.dark)
        val accent = planAccentColor(s.dark)
        val muted = subTextColor(s.dark)

        views.setTextViewText(
            R.id.widget_plans_title,
            s.plansTitle ?: context.getString(R.string.widget_plans_title)
        )
        views.setTextColor(R.id.widget_plans_title, accent)
        views.setTextViewText(
            R.id.widget_plans_count,
            s.plansCount ?: context.getString(R.string.widget_plans_count_default)
        )
        views.setTextColor(R.id.widget_plans_count, accent)
        views.setInt(
            R.id.widget_plans_count,
            "setBackgroundResource",
            if (s.dark) R.drawable.widget_chip_sage_dark else R.drawable.widget_chip_sage
        )
        views.setInt(
            R.id.widget_plans_accent,
            "setBackgroundResource",
            if (s.dark) R.drawable.widget_accent_bar_dark else R.drawable.widget_accent_bar
        )

        // 头部那条细进度 = 已完成 / 总数
        views.setProgressBar(R.id.widget_plans_bar, 100, s.plansProgress, false)

        val empty = !s.plansEmptyText.isNullOrBlank()
        views.setViewVisibility(
            R.id.widget_plans_rows,
            if (empty) View.GONE else View.VISIBLE
        )
        views.setViewVisibility(
            R.id.widget_plans_empty,
            if (empty) View.VISIBLE else View.GONE
        )

        if (empty) {
            views.setTextViewText(R.id.widget_plans_empty_title, s.plansEmptyText ?: "")
            views.setTextColor(R.id.widget_plans_empty_title, main)
            val hint = s.plansEmptyHint
            if (hint.isNullOrBlank()) {
                views.setViewVisibility(R.id.widget_plans_empty_hint, View.GONE)
            } else {
                views.setViewVisibility(R.id.widget_plans_empty_hint, View.VISIBLE)
                views.setTextViewText(R.id.widget_plans_empty_hint, hint)
                views.setTextColor(R.id.widget_plans_empty_hint, muted)
            }
        } else {
            val rows = intArrayOf(
                R.id.widget_plan_row_1,
                R.id.widget_plan_row_2,
                R.id.widget_plan_row_3
            )
            val rings = intArrayOf(
                R.id.widget_plan_ring_1,
                R.id.widget_plan_ring_2,
                R.id.widget_plan_ring_3
            )
            val times = intArrayOf(
                R.id.widget_plan_time_1,
                R.id.widget_plan_time_2,
                R.id.widget_plan_time_3
            )
            val lines = intArrayOf(
                R.id.widget_plan_line_1,
                R.id.widget_plan_line_2,
                R.id.widget_plan_line_3
            )
            val texts = arrayOf(s.planLine1, s.planLine2, s.planLine3)
            val timeTexts = arrayOf(s.planTime1, s.planTime2, s.planTime3)

            for (i in 0..2) {
                val text = texts[i]
                if (text.isNullOrBlank()) {
                    views.setViewVisibility(rows[i], View.GONE)
                    continue
                }
                views.setViewVisibility(rows[i], View.VISIBLE)
                views.setTextViewText(lines[i], text)

                // 没有时间的是「还有 N 项没做」这种汇总行：去掉圆点与时间列，
                // 让它从行首开始排，和真正的计划区分开。
                val time = timeTexts[i]
                val hasTime = !time.isNullOrBlank()
                views.setViewVisibility(times[i], if (hasTime) View.VISIBLE else View.GONE)
                views.setViewVisibility(rings[i], if (hasTime) View.VISIBLE else View.GONE)
                if (hasTime) {
                    views.setTextViewText(times[i], time)
                    views.setTextColor(times[i], planTimeColor(s.dark))
                }
                views.setTextColor(lines[i], if (hasTime) main else muted)
            }
        }

        // 底部「查看全部」：有内容才显示，空状态没有可看的东西
        val footer = s.plansFooter
        if (empty || footer.isNullOrBlank()) {
            views.setViewVisibility(R.id.widget_plans_footer, View.GONE)
        } else {
            views.setViewVisibility(R.id.widget_plans_footer, View.VISIBLE)
            views.setTextViewText(R.id.widget_plans_footer, footer)
            views.setTextColor(R.id.widget_plans_footer, planFooterColor(s.dark))
        }

        views.setOnClickPendingIntent(R.id.widget_plans_root, plansIntent(context, 14))
        return views
    }

    /**
     * 走时区：运行中交给 Chronometer，暂停 / 空闲显示 Dart 算好的静态时间。
     *
     * 两个必须踩准的点：
     * 1. **base 是 `elapsedRealtime`（开机以来的毫秒），不是墙上时间**。
     *    Dart 推来的是 epoch 毫秒，直接塞进去会显示成 `498923:13:34`
     *    这种「从 1970 年数起」的数字。这里先算出剩余 / 已过的相对毫秒，
     *    再用当前 elapsedRealtime 折算成 base。
     * 2. 倒计时要先 `setChronometerCountDown(true)`（API 24 起），
     *    否则系统一直往上数。
     *
     * 字号用 [RemoteViews.setTextViewTextSize]（API 16）而不是 `setFloat`：
     * 后者是 API 31 才有的，在 Android 10 上会直接找不到方法。
     */
    private fun applyClock(
        views: RemoteViews,
        clockId: Int,
        textId: Int,
        state: WidgetState,
        staticText: String,
        color: Int,
        sizeSp: Float
    ) {
        if (state.running) {
            views.setViewVisibility(clockId, View.VISIBLE)
            views.setViewVisibility(textId, View.GONE)
            views.setTextColor(clockId, color)
            views.setTextViewTextSize(clockId, TypedValue.COMPLEX_UNIT_SP, sizeSp)

            val uptime = android.os.SystemClock.elapsedRealtime()
            val wall = System.currentTimeMillis()
            if (state.countdown && state.endMs > 0L) {
                // 还剩多久（墙上时间差，不受系统休眠影响）
                val remaining = (state.endMs - wall).coerceAtLeast(0L)
                views.setChronometerCountDown(clockId, true)
                views.setChronometer(clockId, uptime + remaining, null, true)
            } else {
                // 已经过了多久
                val elapsed = if (state.startMs > 0L) {
                    (wall - state.startMs).coerceAtLeast(0L)
                } else {
                    0L
                }
                views.setChronometerCountDown(clockId, false)
                views.setChronometer(clockId, uptime - elapsed, null, true)
            }
        } else {
            views.setViewVisibility(clockId, View.GONE)
            views.setViewVisibility(textId, View.VISIBLE)
            views.setTextViewText(textId, staticText)
            views.setTextColor(textId, color)
            views.setTextViewTextSize(textId, TypedValue.COMPLEX_UNIT_SP, sizeSp)
        }
    }

    private fun applyBackground(views: RemoteViews, dark: Boolean) {
        views.setInt(
            R.id.widget_root,
            "setBackgroundResource",
            if (dark) R.drawable.widget_bg_dark else R.drawable.widget_bg_light
        )
    }

    private fun textColor(dark: Boolean): Int =
        if (dark) Color.parseColor("#EDEFF1") else Color.parseColor("#2F3A3F")

    private fun subTextColor(dark: Boolean): Int =
        if (dark) Color.parseColor("#A6B0B6") else Color.parseColor("#6B767B")

    /** 计划组件的主色：取 App 主题里的鼠尾草绿，比灰字有精神 */
    private fun planAccentColor(dark: Boolean): Int =
        if (dark) Color.parseColor("#A9C4B3") else Color.parseColor("#4C6A5A")

    /** 底部「查看全部」比标题再淡一档，是出口不是重点 */
    private fun planFooterColor(dark: Boolean): Int =
        if (dark) Color.parseColor("#99A9C4B3") else Color.parseColor("#B34C6A5A")

    /** 计划时间用一点陶土色，和时间本身「有温度」的感觉对得上 */
    private fun planTimeColor(dark: Boolean): Int =
        if (dark) Color.parseColor("#E0A08F") else Color.parseColor("#C1735F")

    // -------------------------------------------------------------------------
    // 点击
    // -------------------------------------------------------------------------

    private fun primaryIntent(context: Context, state: WidgetState): PendingIntent {
        if (!state.hasTimer) {
            // 空闲时没有「该跑哪一项」的答案：交给应用去选
            return openIntent(context, timer = true)
        }
        val action = if (state.running) {
            FocusTimerNotifications.ACTION_PAUSE
        } else {
            FocusTimerNotifications.ACTION_RESUME
        }
        val intent = Intent(context, TimerWidgetProvider::class.java).apply {
            this.action = ACTION_PRIMARY
            putExtra("timer_action", action)
        }
        return PendingIntent.getBroadcast(
            context,
            11,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun openIntent(context: Context, timer: Boolean): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra(MainActivity.EXTRA_TIMER_ACTION, if (timer) "openTimer" else "openHome")
        }
        return PendingIntent.getActivity(
            context,
            if (timer) 12 else 13,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    /** 计划组件整块点击：进「计划」页 */
    private fun plansIntent(context: Context, requestCode: Int): PendingIntent {
        val intent = Intent(context, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            putExtra(MainActivity.EXTRA_TIMER_ACTION, "openPlans")
        }
        return PendingIntent.getActivity(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
    }

    /** 组件上的按钮点击统一走这里 */
    fun handleAction(context: Context, action: String?) {
        when (action) {
            ACTION_PRIMARY -> {
                // 应用进程被回收时 activity 为 null，必须把 context 递下去，
                // 否则点击会静默失败（桌面看着像按钮坏了）。
                val running = state(context).running
                FocusTimerNotifications.deliverAction(
                    if (running) FocusTimerNotifications.ACTION_PAUSE
                    else FocusTimerNotifications.ACTION_RESUME,
                    context.applicationContext
                )
            }
            ACTION_OPEN -> {
                val intent = Intent(context, MainActivity::class.java).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    putExtra(MainActivity.EXTRA_TIMER_ACTION, "openTimer")
                }
                context.startActivity(intent)
            }
            ACTION_REFRESH -> updateAll(context)
        }
    }
}

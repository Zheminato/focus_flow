package com.cantfocus.mobile

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import org.json.JSONArray
import org.json.JSONObject

/**
 * 计划提醒与「计时结束」的系统闹钟。
 *
 * 为什么必须有这一层：Flutter 的 Dart 代码在应用进入后台后会被挂起，
 * 甚至随进程一起被回收。只靠 Dart 的定时器，倒计时归零时通知根本发不出来。
 * 系统闹钟是唯一在息屏 + 进程已死时仍然会响的机制。
 *
 * 低功耗：
 * - 只在「有计划提醒」或「正在倒计时」时才存在闹钟，用完即取消；
 * - 用 `setExactAndAllowWhileIdle`（拿到精确闹钟权限时），
 *   否则退回不精确的 `setAndAllowWhileIdle`，不申请唤醒锁；
 * - 醒来只发一条通知就结束，不做任何周期任务。
 *
 * 持久化：条目存在 SharedPreferences 里，开机 / 应用更新后按原时间重排，
 * 否则重启一次所有提醒都丢了。
 */
object FocusAlarms {

    private const val PREFS = "focus_flow_alarms"
    private const val KEY_ENTRIES = "entries"

    /** 最近一次「计时结束」的标题 / 正文（Dart 按当前语言写好），跨取消保留 */
    private const val KEY_TIMER_END_COPY = "timerEndCopy"

    private const val KIND_TIMER = "timer"
    private const val KIND_PLAN = "plan"

    private const val REQ_TIMER_END = 9001
    private const val REQ_PLAN_BASE = 20000

    const val ACTION_TIMER_END = "com.cantfocus.mobile.ALARM_TIMER_END"
    const val ACTION_PLAN_REMINDER = "com.cantfocus.mobile.ALARM_PLAN_REMINDER"

    private const val EXTRA_KIND = "kind"
    private const val EXTRA_ID = "id"
    private const val EXTRA_AT = "at"
    private const val EXTRA_TITLE = "title"
    private const val EXTRA_TEXT = "text"
    private const val EXTRA_BIG_TEXT = "bigText"
    private const val EXTRA_PLAN_ID = "planId"

    private fun planRequestCode(id: Int): Int = REQ_PLAN_BASE + (id and 0x3FFF)

    // -------------------------------------------------------------------------
    // 计时结束
    // -------------------------------------------------------------------------

    /**
     * 安排一次「倒计时结束」闹钟。
     *
     * 重复调用会覆盖同一个 PendingIntent（requestCode 固定），
     * 所以暂停/继续来回切不会堆出一串闹钟。
     */
    fun scheduleTimerEnd(
        context: Context,
        triggerAt: Long,
        title: String,
        text: String,
        bigText: String
    ) {
        val app = context.applicationContext
        if (triggerAt <= System.currentTimeMillis()) {
            cancelTimerEnd(app)
            return
        }
        val intent = Intent(app, FocusAlarmReceiver::class.java).apply {
            action = ACTION_TIMER_END
            putExtra(EXTRA_KIND, KIND_TIMER)
            putExtra(EXTRA_TITLE, title)
            putExtra(EXTRA_TEXT, text)
            putExtra(EXTRA_BIG_TEXT, bigText)
        }
        setAlarm(app, triggerAt, pending(app, REQ_TIMER_END, intent))
        // 结束文案单独存一份，不随「取消闹钟」一起删：
        // 到点那一刻 Dart 与服务的 Handler 会同时收尾，谁先谁后不确定，
        // 条目被先删掉的话兜底路径就只能拿到「计时中」的快照文案了。
        app.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString(
                KEY_TIMER_END_COPY,
                JSONObject()
                    .put("title", title)
                    .put("text", text)
                    .put("bigText", bigText)
                    .toString()
            )
            .apply()
        saveEntry(
            app,
            JSONObject()
                .put("kind", KIND_TIMER)
                .put("id", 0)
                .put("at", triggerAt)
                .put("title", title)
                .put("text", text)
                .put("bigText", bigText)
        )
    }

    fun cancelTimerEnd(context: Context) {
        val app = context.applicationContext
        val intent = Intent(app, FocusAlarmReceiver::class.java).apply {
            action = ACTION_TIMER_END
        }
        val pendingIntent = PendingIntent.getBroadcast(
            app,
            REQ_TIMER_END,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        alarmManager(app)?.cancel(pendingIntent)
        pendingIntent.cancel()
        removeEntry(app, KIND_TIMER, 0)
    }

    /** 到点提醒的文案：排闹钟时由 Dart 按当前语言写好，这里只负责取回来 */
    data class AlarmCopy(val title: String, val text: String, val bigText: String)

    /**
     * 取「计时结束」这次闹钟上存着的文案。
     *
     * 服务内的 Handler 也是到点收尾的一条路径，但它手上只有常驻通知的快照
     * （`倒计时 · 计时中`）。直接拿快照当结束文案，用户会在到点那一刻看到
     * 一条「计时中」的通知——V1.1.0 装到手机上就是这个观感。
     * 结束文案只有 Dart 侧有（多语言），排闹钟时已经存过一份，这里取回来用。
     *
     * 需要在 [cancelTimerEnd] 之前调用：取消会把条目一起删掉。
     */
    fun savedTimerEndCopy(context: Context): AlarmCopy? {
        val app = context.applicationContext
        val raw = app.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_TIMER_END_COPY, null)
        if (raw != null) {
            try {
                val json = JSONObject(raw)
                val text = json.optString("text")
                if (text.isNotBlank()) {
                    return AlarmCopy(
                        title = json.optString("title"),
                        text = text,
                        bigText = json.optString("bigText").ifBlank { text }
                    )
                }
            } catch (_: Exception) {
                // 解析失败就退回条目里的那一份
            }
        }
        val entry = readEntries(app).firstOrNull { it.optString("kind") == KIND_TIMER }
            ?: return null
        val title = entry.optString("title")
        val text = entry.optString("text")
        if (text.isBlank()) {
            return null
        }
        return AlarmCopy(
            title = title,
            text = text,
            bigText = entry.optString("bigText").ifBlank { text }
        )
    }

    // -------------------------------------------------------------------------
    // 计划提醒
    // -------------------------------------------------------------------------

    /**
     * 安排一条计划提醒。[id] 由 Dart 侧生成，同一个计划实例的开始前提醒与
     * 到期提醒各有自己的 id，因此不会互相覆盖。
     */
    fun schedulePlanReminder(
        context: Context,
        id: Int,
        triggerAt: Long,
        title: String,
        text: String,
        bigText: String,
        planId: String
    ) {
        val app = context.applicationContext
        if (triggerAt <= System.currentTimeMillis()) {
            return
        }
        val intent = Intent(app, FocusAlarmReceiver::class.java).apply {
            action = ACTION_PLAN_REMINDER
            putExtra(EXTRA_KIND, KIND_PLAN)
            putExtra(EXTRA_ID, id)
            putExtra(EXTRA_TITLE, title)
            putExtra(EXTRA_TEXT, text)
            putExtra(EXTRA_BIG_TEXT, bigText)
            putExtra(EXTRA_PLAN_ID, planId)
        }
        setAlarm(app, triggerAt, pending(app, planRequestCode(id), intent))
        saveEntry(
            app,
            JSONObject()
                .put("kind", KIND_PLAN)
                .put("id", id)
                .put("at", triggerAt)
                .put("title", title)
                .put("text", text)
                .put("bigText", bigText)
                .put("planId", planId)
        )
    }

    fun cancelPlanReminder(context: Context, id: Int) {
        val app = context.applicationContext
        val intent = Intent(app, FocusAlarmReceiver::class.java).apply {
            action = ACTION_PLAN_REMINDER
        }
        val pendingIntent = PendingIntent.getBroadcast(
            app,
            planRequestCode(id),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        alarmManager(app)?.cancel(pendingIntent)
        pendingIntent.cancel()
        removeEntry(app, KIND_PLAN, id)
        FocusNotifications.cancelPlanReminder(app, id)
    }

    /** 清空全部计划提醒（重建提醒表时先整体撤掉，避免残留旧闹钟） */
    fun cancelAllPlanReminders(context: Context) {
        val app = context.applicationContext
        val remaining = JSONArray()
        for (entry in readEntries(app)) {
            if (entry.optString("kind") != KIND_PLAN) {
                // 计时结束的闹钟不属于「计划提醒」，原样保留，否则开机重排会丢
                remaining.put(entry)
                continue
            }
            val id = entry.optInt("id", 0)
            val intent = Intent(app, FocusAlarmReceiver::class.java).apply {
                action = ACTION_PLAN_REMINDER
            }
            val pendingIntent = PendingIntent.getBroadcast(
                app,
                planRequestCode(id),
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
            alarmManager(app)?.cancel(pendingIntent)
            pendingIntent.cancel()
            FocusNotifications.cancelPlanReminder(app, id)
        }
        writeEntries(app, remaining)
    }

    // -------------------------------------------------------------------------
    // 开机 / 应用更新后重排
    // -------------------------------------------------------------------------

    fun rescheduleAll(context: Context) {
        val app = context.applicationContext
        val now = System.currentTimeMillis()
        val kept = JSONArray()
        for (entry in readEntries(app)) {
            val at = entry.optLong("at", 0L)
            // 过期超过一天的条目直接丢掉：没必要为一个昨天的提醒在开机时唤醒
            if (at <= now - 24 * 60 * 60 * 1000L) {
                continue
            }
            kept.put(entry)
            if (at <= now) {
                continue
            }
            val kind = entry.optString("kind")
            if (kind == KIND_TIMER) {
                scheduleTimerEnd(
                    app,
                    at,
                    entry.optString("title"),
                    entry.optString("text"),
                    entry.optString("bigText")
                )
            } else if (kind == KIND_PLAN) {
                schedulePlanReminder(
                    app,
                    entry.optInt("id"),
                    at,
                    entry.optString("title"),
                    entry.optString("text"),
                    entry.optString("bigText"),
                    entry.optString("planId")
                )
            }
        }
        writeEntries(app, kept)
    }

    // -------------------------------------------------------------------------
    // 内部
    // -------------------------------------------------------------------------

    private fun alarmManager(context: Context): AlarmManager? =
        context.getSystemService(AlarmManager::class.java)

    private fun pending(context: Context, requestCode: Int, intent: Intent): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            requestCode,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )

    /**
     * 精确优先，拿不到权限就降级。
     *
     * `setAlarmClock` 是最可靠的一档：系统当闹钟对待，Doze 也会准点叫醒，
     * 小米 / OPPO / 华为等厂商的省电策略也不会拦。Android 12 起需要精确闹钟
     * 权限，拿不到时退回 `setExactAndAllowWhileIdle` / `setAndAllowWhileIdle`。
     */
    private fun setAlarm(context: Context, triggerAt: Long, pendingIntent: PendingIntent) {
        val manager = alarmManager(context) ?: return
        try {
            val canExact = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                manager.canScheduleExactAlarms()
            } else {
                true
            }
            if (canExact) {
                // setAlarmClock 的 showIntent 是「闹钟响铃时点状态栏图标」跳转用的
                val showIntent = PendingIntent.getActivity(
                    context,
                    0,
                    Intent(context, MainActivity::class.java).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    },
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
                )
                val info = AlarmManager.AlarmClockInfo(triggerAt, showIntent)
                manager.setAlarmClock(info, pendingIntent)
            } else {
                manager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAt,
                    pendingIntent
                )
            }
        } catch (_: SecurityException) {
            try {
                manager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    triggerAt,
                    pendingIntent
                )
            } catch (_: Exception) {
                // 完全排不上就放弃这一条，不崩溃
            }
        } catch (_: Exception) {
            // 同上
        }
    }

    fun canScheduleExact(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) {
            return true
        }
        return alarmManager(context)?.canScheduleExactAlarms() ?: false
    }

    private fun readEntries(context: Context): List<JSONObject> {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getString(KEY_ENTRIES, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).mapNotNull { array.optJSONObject(it) }
        } catch (_: Exception) {
            emptyList()
        }
    }

    private fun writeEntries(context: Context, array: JSONArray) {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_ENTRIES, array.toString())
            .apply()
    }

    /** 同 kind + id 只保留一条，避免反复排程把列表撑大 */
    private fun saveEntry(context: Context, entry: JSONObject) {
        val kind = entry.optString("kind")
        val id = entry.optInt("id", 0)
        val array = JSONArray()
        for (existing in readEntries(context)) {
            if (existing.optString("kind") == kind && existing.optInt("id", 0) == id) {
                continue
            }
            array.put(existing)
        }
        array.put(entry)
        writeEntries(context, array)
    }

    private fun removeEntry(context: Context, kind: String, id: Int) {
        val array = JSONArray()
        for (existing in readEntries(context)) {
            if (existing.optString("kind") == kind && existing.optInt("id", 0) == id) {
                continue
            }
            array.put(existing)
        }
        writeEntries(context, array)
    }
}

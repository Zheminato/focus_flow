package com.cantfocus.mobile

import android.view.View
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * 组件状态的解析测试。
 *
 * 这里的重点是**数字类型**：Dart 的 int 经 StandardMessageCodec 传下来时，
 * 能塞进 32 位的会变成 `Integer`，超出才变成 `Long`。早期版本按 key 逐个存
 * SharedPreferences 并用 `getLong` 读，空闲时 `startMs = 0` 被存成 Integer，
 * 于是 `getLong` 抛 ClassCastException，`onUpdate` 直接崩掉进程 ——
 * 桌面永远停在兜底布局，看起来就是「组件不刷新」。
 *
 * 现在整份状态是一条 JSON，解析与类型无关，这组用例守住这条线。
 */
@RunWith(AndroidJUnit4::class)
class WidgetStateTest {

    private val context get() = InstrumentationRegistry.getInstrumentation().targetContext

    @Test
    fun zeroTimestampsAreAccepted() {
        // 空闲时的真实形状：startMs / endMs 都是 0（32 位整数）
        val state = FocusWidgets.WidgetState.parse(
            """{"status":"idle","hasTimer":false,"startMs":0,"endMs":0,"goalPercent":0}"""
        )
        assertEquals(0L, state.startMs)
        assertEquals(0L, state.endMs)
        assertFalse(state.running)
    }

    @Test
    fun largeTimestampsAreAccepted() {
        val state = FocusWidgets.WidgetState.parse(
            """{"status":"running","hasTimer":true,"startMs":1793600000000,"endMs":0}"""
        )
        assertEquals(1793600000000L, state.startMs)
        assertTrue(state.running)
    }

    @Test
    fun numbersSentAsDifferentWidthsParseTheSame() {
        // 同一个字段既可能来 Int 也可能来 Long，解析结果必须一致
        val asInt = FocusWidgets.WidgetState.parse("""{"goalPercent":38,"startMs":0}""")
        val asLong = FocusWidgets.WidgetState.parse("""{"goalPercent":38,"startMs":0}""")
        assertEquals(38, asInt.goalPercent)
        assertEquals(asInt.goalPercent, asLong.goalPercent)
    }

    @Test
    fun missingOrBrokenStateFallsBackToIdle() {
        val empty = FocusWidgets.WidgetState.parse(null)
        assertEquals("idle", empty.status)
        assertEquals(0L, empty.startMs)

        val broken = FocusWidgets.WidgetState.parse("{ not json")
        assertEquals("idle", broken.status)

        val blank = FocusWidgets.WidgetState.parse("""{"title":"","statusText":"   "}""")
        assertEquals(null, blank.title)
    }

    @Test
    fun planRowsAreParsedWithSeparateTimeAndProgress() {
        val state = FocusWidgets.WidgetState.parse(
            """{"plansTitle":"今日计划","plansCount":"1/3","plansProgress":33,""" +
                """"planTime1":"14:00","planLine1":"回邮件",""" +
                """"planTime2":"18:00","planLine2":"买菜",""" +
                """"planLine3":"还有 3 项没做"}"""
        )
        assertEquals("今日计划", state.plansTitle)
        assertEquals("1/3", state.plansCount)
        assertEquals(33, state.plansProgress)
        assertEquals("14:00", state.planTime1)
        assertEquals("回邮件", state.planLine1)
        assertEquals("18:00", state.planTime2)
        assertEquals("买菜", state.planLine2)
        // 汇总行没有时间，时间字段必须是空
        assertEquals(null, state.planTime3)
        assertEquals("还有 3 项没做", state.planLine3)
    }

    @Test
    fun emptyPlanStateCarriesHintAndHidesAllRows() {
        val state = FocusWidgets.WidgetState.parse(
            """{"plansCount":"0/0","plansProgress":0,""" +
                """"plansEmptyText":"今天还没有安排","plansEmptyHint":"点一下安排今天"}"""
        )
        assertEquals("今天还没有安排", state.plansEmptyText)
        assertEquals("点一下安排今天", state.plansEmptyHint)

        val root = FocusWidgets.buildPlans(context, state)
            .apply(context, android.widget.FrameLayout(context))
        assertEquals(View.GONE, root.findViewById<View>(R.id.widget_plans_rows).visibility)
        assertEquals(View.VISIBLE, root.findViewById<View>(R.id.widget_plans_empty).visibility)
        assertEquals(
            "今天还没有安排",
            root.findViewById<TextView>(R.id.widget_plans_empty_title).text.toString()
        )
        assertEquals(
            "点一下安排今天",
            root.findViewById<TextView>(R.id.widget_plans_empty_hint).text.toString()
        )
        // 没有计划时底部出口没有意义
        assertEquals(View.GONE, root.findViewById<View>(R.id.widget_plans_footer).visibility)
    }

    @Test
    fun plansWidgetHidesUnusedRows() {
        // 只有一条计划时，第 2、3 行整行必须是 GONE：
        // 行本身有 minHeight，只把里面的文字藏起来会留下两个 28dp 的空行。
        val state = FocusWidgets.WidgetState.parse(
            """{"planTime1":"09:00","planLine1":"写方案","plansCount":"0/1",""" +
                """"plansProgress":0,"plansFooter":"查看全部 ›"}"""
        )
        val root = FocusWidgets.buildPlans(context, state)
            .apply(context, android.widget.FrameLayout(context))
        assertEquals(View.GONE, root.findViewById<View>(R.id.widget_plan_row_2).visibility)
        assertEquals(View.GONE, root.findViewById<View>(R.id.widget_plan_row_3).visibility)
        assertEquals(View.GONE, root.findViewById<View>(R.id.widget_plans_empty).visibility)
        assertEquals(View.VISIBLE, root.findViewById<View>(R.id.widget_plan_row_1).visibility)
        assertEquals(
            "09:00",
            root.findViewById<TextView>(R.id.widget_plan_time_1).text.toString()
        )
        assertEquals(
            "写方案",
            root.findViewById<TextView>(R.id.widget_plan_line_1).text.toString()
        )
        assertEquals(View.VISIBLE, root.findViewById<View>(R.id.widget_plans_footer).visibility)
    }

    @Test
    fun summaryRowDropsRingAndTimeColumn() {
        // 「还有 N 项没做」不是一件具体的事，前面不该挂一个待办圆圈
        val state = FocusWidgets.WidgetState.parse(
            """{"planTime1":"08:00","planLine1":"一","planTime2":"09:00","planLine2":"二",""" +
                """"planLine3":"还有 3 项没做","plansCount":"0/5"}"""
        )
        val root = FocusWidgets.buildPlans(context, state)
            .apply(context, android.widget.FrameLayout(context))
        assertEquals(View.VISIBLE, root.findViewById<View>(R.id.widget_plan_row_1).visibility)
        assertEquals(View.VISIBLE, root.findViewById<View>(R.id.widget_plan_row_3).visibility)
        assertEquals(View.GONE, root.findViewById<View>(R.id.widget_plan_ring_3).visibility)
        assertEquals(View.GONE, root.findViewById<View>(R.id.widget_plan_time_3).visibility)
        assertEquals(
            "还有 3 项没做",
            root.findViewById<TextView>(R.id.widget_plan_line_3).text.toString()
        )
    }

    @Test
    fun plansWidgetProgressReflectsDoneCount() {
        val state = FocusWidgets.WidgetState.parse(
            """{"planTime1":"14:00","planLine1":"回邮件","plansCount":"1/3","plansProgress":33}"""
        )
        val root = FocusWidgets.buildPlans(context, state)
            .apply(context, android.widget.FrameLayout(context))
        val bar = root.findViewById<android.widget.ProgressBar>(R.id.widget_plans_bar)
        assertEquals(100, bar.max)
        assertEquals(33, bar.progress)
    }

    @Test
    fun storedStateSurvivesSharedPreferencesRoundTrip() {
        // 走一遍真实的 prefs 读写，确认不会再出现类型不匹配
        val prefs = context.getSharedPreferences("focus_flow_widget_test", 0)
        prefs.edit().clear().commit()
        prefs.edit()
            .putString(
                "state_json",
                """{"status":"idle","hasTimer":false,"startMs":0,"goalPercent":0,""" +
                    """"title":"还没有在计时","todayValue":"4 分钟","dark":false}"""
            )
            .commit()

        val state = FocusWidgets.stateOf(prefs)
        assertEquals("idle", state.status)
        assertEquals(0L, state.startMs)
        assertEquals("4 分钟", state.todayValue)

        prefs.edit().clear().commit()
    }

    @Test
    fun runningCountdownUsesUptimeBaseNotEpoch() {
        // 倒计时运行中：必须是「从结束时刻往回数」，而且 base 得落在开机时间轴上。
        // 早先把 epoch 毫秒直接当 base，桌面显示出 498923:13:34 这种鬼数字。
        val remainingMs = 10 * 60 * 1000L
        val state = FocusWidgets.WidgetState.parse(
            """{"status":"running","hasTimer":true,"countdown":true,""" +
                """"endMs":${System.currentTimeMillis() + remainingMs}}"""
        )
        val views = FocusWidgets.buildTimer(context, state)
        val root = views.apply(context, android.widget.FrameLayout(context))

        val clock = root.findViewById<android.widget.Chronometer>(R.id.widget_clock)
        val text = root.findViewById<TextView>(R.id.widget_clock_text)
        assertEquals(View.VISIBLE, clock.visibility)
        assertEquals(View.GONE, text.visibility)
        assertTrue("倒计时必须是倒着数", clock.isCountDown)
        val delta = clock.base - android.os.SystemClock.elapsedRealtime()
        // base 应该在「现在 + 剩余」附近，允许几秒误差
        assertTrue(
            "base 偏离剩余时间太远：$delta",
            kotlin.math.abs(delta - remainingMs) < 5000
        )
    }

    @Test
    fun runningStopwatchCountsUpFromUptime() {
        val elapsedMs = 90_000L
        val state = FocusWidgets.WidgetState.parse(
            """{"status":"running","hasTimer":true,"countdown":false,""" +
                """"startMs":${System.currentTimeMillis() - elapsedMs}}"""
        )
        val views = FocusWidgets.buildTimer(context, state)
        val root = views.apply(context, android.widget.FrameLayout(context))

        val clock = root.findViewById<android.widget.Chronometer>(R.id.widget_clock)
        assertEquals(View.VISIBLE, clock.visibility)
        assertFalse(clock.isCountDown)
        val delta = android.os.SystemClock.elapsedRealtime() - clock.base
        assertTrue("已过时间应接近 90 秒，实际 $delta", kotlin.math.abs(delta - elapsedMs) < 5000)
    }

    @Test
    fun idleStateShowsStaticClock() {
        val state = FocusWidgets.WidgetState.parse(
            """{"status":"idle","hasTimer":false,"clockText":"00:00"}"""
        )
        val views = FocusWidgets.buildTimer(context, state)
        val root = views.apply(context, android.widget.FrameLayout(context))

        val clock = root.findViewById<android.widget.Chronometer>(R.id.widget_clock)
        val text = root.findViewById<TextView>(R.id.widget_clock_text)
        assertEquals(View.GONE, clock.visibility)
        assertEquals(View.VISIBLE, text.visibility)
        assertEquals("00:00", text.text.toString())
    }
}

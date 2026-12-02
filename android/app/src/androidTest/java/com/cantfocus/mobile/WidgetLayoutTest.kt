package com.cantfocus.mobile

import android.content.Context
import android.view.View
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.TextView
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry

import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

/**
 * 桌面小组件布局的「真机 inflate」测试。
 *
 * 为什么非要上设备跑：RemoteViews 只允许白名单里的控件，用了别的控件
 * 编译、lint、单元测试全都不报错，只有桌面真正 inflate 时才抛
 * InflateException —— 用户看到的就是「加载窗口小工具时出现问题」。
 * 这条用例把两个布局真的 apply 一遍，并检查兜底文案不是空的。
 */
@RunWith(AndroidJUnit4::class)
class WidgetLayoutTest {

    private val context: Context
        get() = InstrumentationRegistry.getInstrumentation().targetContext

    private fun inflate(layoutId: Int): View {
        val views = android.widget.RemoteViews(context.packageName, layoutId)
        return views.apply(context, FrameLayout(context))
    }

    @Test
    fun timerWidgetLayoutInflates() {
        val root = inflate(R.layout.widget_timer_small)
        assertNotNull("小尺寸组件缺少标题", root.findViewById<TextView>(R.id.widget_title))
        assertNotNull("小尺寸组件缺少走时区", root.findViewById<TextView>(R.id.widget_clock_text))
        assertNotNull("小尺寸组件缺少主按钮", root.findViewById<TextView>(R.id.widget_primary))
        assertNotNull("小尺寸组件缺少打开入口", root.findViewById<TextView>(R.id.widget_open))
    }

    @Test
    fun overviewWidgetLayoutInflates() {
        val root = inflate(R.layout.widget_overview_medium)
        assertNotNull("中尺寸组件缺少今日时长", root.findViewById<TextView>(R.id.widget_today_value))
        assertNotNull("中尺寸组件缺少目标进度条", root.findViewById<View>(R.id.widget_goal_bar))
        assertNotNull("中尺寸组件缺少计时标题", root.findViewById<TextView>(R.id.widget_timer_title))
        assertNotNull("中尺寸组件缺少主按钮", root.findViewById<TextView>(R.id.widget_primary))
    }

    @Test
    fun emptyStateTextIsNotBlank() {
        // 应用从没启动过、或者刚把组件拖到桌面时，用户看到的就是 XML 里的兜底文案。
        // 之前这里全是空串，桌面上只剩一个 00:00 和两个空胶囊。
        val timer = inflate(R.layout.widget_timer_small)
        val title = timer.findViewById<TextView>(R.id.widget_title)
        val status = timer.findViewById<TextView>(R.id.widget_status)
        val action = timer.findViewById<TextView>(R.id.widget_primary)
        assertTrue("标题兜底文案不能为空", title.text.isNotEmpty())
        assertTrue("状态兜底文案不能为空", status.text.isNotEmpty())
        assertTrue("按钮兜底文案不能为空", action.text.isNotEmpty())
    }

    @Test
    fun plansWidgetLayoutInflates() {
        // RemoteViews 白名单只在真机上炸，必须整份 apply 一遍
        val root = inflate(R.layout.widget_plans_medium)
        assertNotNull("计划组件缺少标题", root.findViewById<TextView>(R.id.widget_plans_title))
        assertNotNull("计划组件缺少计数胶囊", root.findViewById<TextView>(R.id.widget_plans_count))
        assertNotNull("计划组件缺少标题竖条", root.findViewById<View>(R.id.widget_plans_accent))
        assertNotNull("计划组件缺少第一行", root.findViewById<TextView>(R.id.widget_plan_line_1))
        // 空状态时第 2、3 行是隐藏的，但必须真实存在（RemoteViews 不能动态加行）
        assertNotNull("计划组件缺少第二行", root.findViewById<TextView>(R.id.widget_plan_line_2))
        assertNotNull("计划组件缺少第三行", root.findViewById<TextView>(R.id.widget_plan_line_3))
        assertNotNull("计划组件缺少第一行时间列", root.findViewById<TextView>(R.id.widget_plan_time_1))
        assertNotNull("计划组件缺少待办圆圈", root.findViewById<ImageView>(R.id.widget_plan_ring_1))
        assertNotNull("计划组件缺少空状态块", root.findViewById<View>(R.id.widget_plans_empty))
    }

    @Test
    fun plansWidgetProgressIsProgressBar() {
        val root = inflate(R.layout.widget_plans_medium)
        val bar = root.findViewById<View>(R.id.widget_plans_bar)
        assertTrue(
            "头部进度条必须是 ProgressBar，自定义 View 会被 RemoteViews 拦下",
            bar is android.widget.ProgressBar
        )
    }

    @Test
    fun plansWidgetEmptyTextIsNotBlank() {
        val root = inflate(R.layout.widget_plans_medium)
        val title = root.findViewById<TextView>(R.id.widget_plans_title)
        val emptyTitle = root.findViewById<TextView>(R.id.widget_plans_empty_title)
        val emptyHint = root.findViewById<TextView>(R.id.widget_plans_empty_hint)
        assertTrue("计划组件标题兜底文案不能为空", title.text.isNotEmpty())
        assertTrue("计划组件空状态文案不能为空", emptyTitle.text.isNotEmpty())
        assertTrue("计划组件空状态提示不能为空", emptyHint.text.isNotEmpty())
    }

    @Test
    fun overViewGoalBarIsProgressBar() {
        val root = inflate(R.layout.widget_overview_medium)
        val bar = root.findViewById<View>(R.id.widget_goal_bar)
        assertTrue(
            "进度条必须是 ProgressBar，才在 RemoteViews 白名单里",
            bar is android.widget.ProgressBar
        )
    }
}

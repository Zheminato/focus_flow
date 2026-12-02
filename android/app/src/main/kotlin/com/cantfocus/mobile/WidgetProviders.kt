package com.cantfocus.mobile

import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.Context
import android.content.Intent

/** 小尺寸：计时组件 */
class TimerWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        FocusWidgets.update(context, appWidgetManager, appWidgetIds, FocusWidgets.Kind.TIMER)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle
    ) {
        // 尺寸变化时重画一次，避免文字按旧尺寸截断
        FocusWidgets.update(
            context, appWidgetManager, intArrayOf(appWidgetId), FocusWidgets.Kind.TIMER
        )
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        FocusWidgets.handleAction(context, intent.action)
    }
}

/** 中尺寸：今日概览组件 */
class OverviewWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        FocusWidgets.update(context, appWidgetManager, appWidgetIds, FocusWidgets.Kind.OVERVIEW)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle
    ) {
        FocusWidgets.update(
            context, appWidgetManager, intArrayOf(appWidgetId), FocusWidgets.Kind.OVERVIEW
        )
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        FocusWidgets.handleAction(context, intent.action)
    }
}

/** 中尺寸：今日计划组件 */
class PlansWidgetProvider : AppWidgetProvider() {

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray
    ) {
        FocusWidgets.update(context, appWidgetManager, appWidgetIds, FocusWidgets.Kind.PLANS)
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetId: Int,
        newOptions: android.os.Bundle
    ) {
        FocusWidgets.update(
            context, appWidgetManager, intArrayOf(appWidgetId), FocusWidgets.Kind.PLANS
        )
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        FocusWidgets.handleAction(context, intent.action)
    }
}

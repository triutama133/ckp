package com.hanumapp.ckp

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.RemoteViews

class CoinVloWidgetProvider : AppWidgetProvider() {

	companion object {
		const val PREFS_NAME = "CoinVloHomeWidget"
		const val KEY_TITLE = "titleLabel"
		const val KEY_AMOUNT = "dailySafeText"
		const val KEY_SUBTITLE = "subtitleText"
		const val KEY_CHAT_BTN = "chatBtnLabel"
		const val KEY_MANUAL_BTN = "manualBtnLabel"
		const val EXTRA_ROUTE = "coinvlo_widget_route"

		fun refreshAllWidgets(context: Context) {
			val manager = AppWidgetManager.getInstance(context)
			val ids = manager.getAppWidgetIds(
				ComponentName(context, CoinVloWidgetProvider::class.java)
			)
			if (ids.isNotEmpty()) {
				for (id in ids) {
					updateWidget(context, manager, id)
				}
			}
		}

		private fun launchIntent(context: Context, route: String, reqCode: Int): PendingIntent {
			val intent = Intent(context, MainActivity::class.java).apply {
				action = Intent.ACTION_VIEW
				putExtra(EXTRA_ROUTE, route)
				flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
			}
			val mutability = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
				PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
			} else {
				PendingIntent.FLAG_UPDATE_CURRENT
			}
			return PendingIntent.getActivity(context, reqCode, intent, mutability)
		}

		fun updateWidget(
			context: Context,
			appWidgetManager: AppWidgetManager,
			appWidgetId: Int
		) {
			val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
			val title = prefs.getString(KEY_TITLE, "Aman jajan hari ini") ?: "Aman jajan hari ini"
			val amount = prefs.getString(KEY_AMOUNT, "Rp 0 / hr") ?: "Rp 0 / hr"
			val subtitle = prefs.getString(KEY_SUBTITLE, "Ketuk Chat untuk catat transaksi")
				?: "Ketuk Chat untuk catat transaksi"
			val chatBtn = prefs.getString(KEY_CHAT_BTN, "💬 Chat") ?: "💬 Chat"
			val manualBtn = prefs.getString(KEY_MANUAL_BTN, "➕ Catat") ?: "➕ Catat"

			val views = RemoteViews(context.packageName, R.layout.coinvlo_home_widget).apply {
				setTextViewText(R.id.widget_title, title)
				setTextViewText(R.id.widget_amount, amount)
				setTextViewText(R.id.widget_subtitle, subtitle)
				setTextViewText(R.id.widget_btn_chat, chatBtn)
				setTextViewText(R.id.widget_btn_manual, manualBtn)

				setOnClickPendingIntent(R.id.widget_root, launchIntent(context, "/home", 701))
				setOnClickPendingIntent(R.id.widget_btn_chat, launchIntent(context, "/chat", 702))
				setOnClickPendingIntent(
					R.id.widget_btn_manual,
					launchIntent(context, "/manual-transaction", 703)
				)
			}
			appWidgetManager.updateAppWidget(appWidgetId, views)
		}
	}

	override fun onUpdate(
		context: Context,
		appWidgetManager: AppWidgetManager,
		appWidgetIds: IntArray
	) {
		for (appWidgetId in appWidgetIds) {
			updateWidget(context, appWidgetManager, appWidgetId)
		}
	}
}

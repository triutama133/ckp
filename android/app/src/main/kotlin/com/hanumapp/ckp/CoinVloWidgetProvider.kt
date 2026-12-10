package com.hanumapp.ckp

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import io.flutter.plugin.common.MethodCall
import org.json.JSONArray

class CoinVloWidgetProvider : AppWidgetProvider() {

	companion object {
		const val PREFS_NAME = "CoinVloHomeWidget"
		const val KEY_TITLE = "titleLabel"
		const val KEY_AMOUNT = "dailySafeText"
		const val KEY_SUBTITLE = "subtitleText"
		const val KEY_HINT = "inputHint"
		const val KEY_HABITS = "habitsJson"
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

		/** Saves what the Dart side sent and redraws every widget on the home screen. */
		fun storeAndRefresh(context: Context, call: MethodCall) {
			val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
			prefs.edit().apply {
				putString(KEY_TITLE, call.argument<String>("titleLabel"))
				putString(KEY_AMOUNT, call.argument<String>("dailySafeText"))
				putString(KEY_SUBTITLE, call.argument<String>("subtitleText"))
				putString(KEY_HINT, call.argument<String>("inputHint"))
				putString(KEY_HABITS, call.argument<String>("habitsJson"))
				apply()
			}
			refreshAllWidgets(context)
		}

		private fun quickAddIntent(
			context: Context,
			text: String?,
			auto: Boolean,
			reqCode: Int
		): PendingIntent {
			val mutability = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
				PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
			} else {
				PendingIntent.FLAG_UPDATE_CURRENT
			}
			return PendingIntent.getActivity(
				context,
				reqCode,
				QuickAddActivity.intentFor(context, text, auto),
				mutability
			)
		}

		fun updateWidget(
			context: Context,
			appWidgetManager: AppWidgetManager,
			appWidgetId: Int
		) {
			val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
			val title = prefs.getString(KEY_TITLE, "Aman jajan hari ini") ?: "Aman jajan hari ini"
			val amount = prefs.getString(KEY_AMOUNT, "Rp 0 / hr") ?: "Rp 0 / hr"
			val subtitle = prefs.getString(KEY_SUBTITLE, "") ?: ""
			val hint = prefs.getString(KEY_HINT, "Ketik: kopi 20rb") ?: "Ketik: kopi 20rb"

			// Up to three one-tap habits: [{"label": "...", "text": "..."}].
			val labels = ArrayList<String>()
			val texts = ArrayList<String>()
			try {
				val arr = JSONArray(prefs.getString(KEY_HABITS, "[]") ?: "[]")
				for (i in 0 until minOf(arr.length(), 3)) {
					val o = arr.getJSONObject(i)
					val label = o.optString("label").trim()
					val text = o.optString("text").trim()
					if (label.isNotEmpty() && text.isNotEmpty()) {
						labels.add(label)
						texts.add(text)
					}
				}
			} catch (_: Exception) {
			}

			val habitIds = intArrayOf(R.id.widget_habit_1, R.id.widget_habit_2, R.id.widget_habit_3)

			val views = RemoteViews(context.packageName, R.layout.coinvlo_home_widget).apply {
				setTextViewText(R.id.widget_title, title)
				setTextViewText(R.id.widget_amount, amount)
				setTextViewText(R.id.widget_subtitle, subtitle)
				setTextViewText(R.id.widget_input, "\u270F\uFE0F  $hint")

				setOnClickPendingIntent(R.id.widget_root, launchIntent(context, "/home", 701))
				setOnClickPendingIntent(R.id.widget_btn_chat, launchIntent(context, "/chat", 702))
				setOnClickPendingIntent(
					R.id.widget_btn_manual,
					launchIntent(context, "/manual-transaction", 703)
				)
				// Typing: open the popup with the keyboard up.
				setOnClickPendingIntent(R.id.widget_input, quickAddIntent(context, null, false, 704))

				setViewVisibility(
					R.id.widget_habits_row,
					if (labels.isEmpty()) View.GONE else View.VISIBLE
				)
				for (i in habitIds.indices) {
					if (i < labels.size) {
						setViewVisibility(habitIds[i], View.VISIBLE)
						setTextViewText(habitIds[i], labels[i])
						// One tap: the popup saves this phrase straight away.
						setOnClickPendingIntent(
							habitIds[i],
							quickAddIntent(context, texts[i], true, 710 + i)
						)
					} else {
						setViewVisibility(habitIds[i], View.GONE)
					}
				}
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

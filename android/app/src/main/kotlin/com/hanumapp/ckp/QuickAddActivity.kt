package com.hanumapp.ckp

import android.content.Context
import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.android.FlutterActivityLaunchConfigs
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * A see-through popup opened from the home-screen widget. It runs the
 * `quickAddMain` Dart entry point, so the same parser that Chat and the
 * notification reply box use saves what the user types (or what a habit
 * button says) without opening the whole app.
 */
class QuickAddActivity : FlutterActivity() {

	companion object {
		const val EXTRA_TEXT = "coinvlo_quick_add_text"
		const val EXTRA_AUTO = "coinvlo_quick_add_auto"

		/** Intent that opens the popup; [text] + [auto] save a habit in one tap. */
		fun intentFor(context: Context, text: String?, auto: Boolean): Intent =
			Intent(context, QuickAddActivity::class.java).apply {
				if (text != null) putExtra(EXTRA_TEXT, text)
				putExtra(EXTRA_AUTO, auto)
				flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TASK
			}
	}

	override fun onCreate(savedInstanceState: Bundle?) {
		super.onCreate(savedInstanceState)
		overridePendingTransition(android.R.anim.fade_in, 0)
	}

	override fun getDartEntrypointFunctionName(): String = "quickAddMain"

	override fun getBackgroundMode(): FlutterActivityLaunchConfigs.BackgroundMode =
		FlutterActivityLaunchConfigs.BackgroundMode.transparent

	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)
		val messenger = flutterEngine.dartExecutor.binaryMessenger

		MethodChannel(messenger, "com.hanumapp.ckp/quick_add").setMethodCallHandler { call, result ->
			when (call.method) {
				"getArgs" -> result.success(
					mapOf(
						"text" to intent.getStringExtra(EXTRA_TEXT),
						"auto" to intent.getBooleanExtra(EXTRA_AUTO, false)
					)
				)
				else -> result.notImplemented()
			}
		}

		// Saving here changes the numbers the widget shows, so the Dart side
		// pushes them just like the main app does.
		MethodChannel(messenger, "com.hanumapp.ckp/widget").setMethodCallHandler { call, result ->
			when (call.method) {
				"updateWidget" -> {
					CoinVloWidgetProvider.storeAndRefresh(this, call)
					result.success(true)
				}
				else -> result.notImplemented()
			}
		}
	}

	override fun finish() {
		super.finish()
		overridePendingTransition(0, android.R.anim.fade_out)
	}
}

package com.hanumapp.ckp

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
	private var shareChannel: MethodChannel? = null
	private var notifReaderChannel: MethodChannel? = null
	private var widgetChannel: MethodChannel? = null
	private var pendingShare: Map<String, String>? = null
	private var pendingWidgetRoute: String? = null

	override fun onCreate(savedInstanceState: Bundle?) {
		super.onCreate(savedInstanceState)
		pendingShare = extractSharePayload(intent)
		pendingWidgetRoute = extractWidgetRoute(intent)
	}

	override fun onNewIntent(intent: Intent) {
		super.onNewIntent(intent)
		setIntent(intent)
		val route = extractWidgetRoute(intent)
		if (route != null) {
			if (widgetChannel != null) {
				widgetChannel?.invokeMethod("onLaunchRoute", route)
			} else {
				pendingWidgetRoute = route
			}
		}
		val payload = extractSharePayload(intent) ?: return
		if (shareChannel != null) {
			shareChannel?.invokeMethod("onShared", payload)
		} else {
			pendingShare = payload
		}
	}

	override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
		super.configureFlutterEngine(flutterEngine)
		// Initialize the FastText platform stub. Native implementation still required.
		FastTextStub(this.applicationContext, flutterEngine.dartExecutor.binaryMessenger)

		val sChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.hanumapp.ckp/share")
		sChannel.setMethodCallHandler { call, result ->
			when (call.method) {
				"getInitialShare" -> {
					result.success(pendingShare)
					pendingShare = null
				}
				else -> result.notImplemented()
			}
		}
		shareChannel = sChannel

		val nChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.hanumapp.ckp/notif_reader")
		nChannel.setMethodCallHandler { call, result ->
			when (call.method) {
				"isPermissionGranted" -> {
					val enabled = NotificationManagerCompat
						.getEnabledListenerPackages(this)
						.contains(packageName)
					result.success(enabled)
				}
				"openPermissionSettings" -> {
					val settingsIntent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
						flags = Intent.FLAG_ACTIVITY_NEW_TASK
					}
					startActivity(settingsIntent)
					result.success(true)
				}
				"setEnabled" -> {
					val enabled = call.argument<Boolean>("enabled") ?: false
					getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
						.edit()
						.putBoolean("flutter.notif_tx_reader_enabled", enabled)
						.apply()
					result.success(true)
				}
				"drainPendingNotifications" -> {
					result.success(CoinVloNotificationListener.drainQueue(this))
				}
				else -> result.notImplemented()
			}
		}
		notifReaderChannel = nChannel

		CoinVloNotificationListener.liveCallback = { payload ->
			notifReaderChannel?.invokeMethod("onNotificationDetected", payload)
		}

		val wChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.hanumapp.ckp/widget")
		wChannel.setMethodCallHandler { call, result ->
			when (call.method) {
				"updateWidget" -> {
					val prefs = getSharedPreferences(CoinVloWidgetProvider.PREFS_NAME, Context.MODE_PRIVATE)
					prefs.edit().apply {
						putString(CoinVloWidgetProvider.KEY_TITLE, call.argument<String>("titleLabel"))
						putString(CoinVloWidgetProvider.KEY_AMOUNT, call.argument<String>("dailySafeText"))
						putString(CoinVloWidgetProvider.KEY_SUBTITLE, call.argument<String>("subtitleText"))
						putString(CoinVloWidgetProvider.KEY_CHAT_BTN, call.argument<String>("chatBtnLabel"))
						putString(CoinVloWidgetProvider.KEY_MANUAL_BTN, call.argument<String>("manualBtnLabel"))
						apply()
					}
					CoinVloWidgetProvider.refreshAllWidgets(this)
					result.success(true)
				}
				"getInitialRoute" -> {
					result.success(pendingWidgetRoute)
					pendingWidgetRoute = null
				}
				else -> result.notImplemented()
			}
		}
		widgetChannel = wChannel
	}

	override fun onDestroy() {
		CoinVloNotificationListener.liveCallback = null
		widgetChannel = null
		super.onDestroy()
	}

	private fun extractWidgetRoute(intent: Intent?): String? {
		val route = intent?.getStringExtra(CoinVloWidgetProvider.EXTRA_ROUTE)?.trim()
		return if (route.isNullOrEmpty()) null else route
	}

	private fun extractSharePayload(intent: Intent?): Map<String, String>? {
		if (intent?.action != Intent.ACTION_SEND) return null
		val type = intent.type ?: return null
		if (type.startsWith("image/")) {
			val uri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
				intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
			} else {
				@Suppress("DEPRECATION")
				intent.getParcelableExtra(Intent.EXTRA_STREAM)
			}
			val cachedPath = uri?.let { copyUriToCache(it) } ?: return null
			return mapOf("type" to "image", "value" to cachedPath)
		}
		if (type == "text/plain") {
			val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim() ?: return null
			if (text.isEmpty()) return null
			return mapOf("type" to "text", "value" to text)
		}
		return null
	}

	private fun copyUriToCache(uri: Uri): String? {
		return try {
			val outFile = File(cacheDir, "shared_receipt_${System.currentTimeMillis()}.jpg")
			contentResolver.openInputStream(uri)?.use { input ->
				FileOutputStream(outFile).use { output ->
					input.copyTo(output)
				}
			} ?: return null
			outFile.absolutePath
		} catch (_: Exception) {
			null
		}
	}
}

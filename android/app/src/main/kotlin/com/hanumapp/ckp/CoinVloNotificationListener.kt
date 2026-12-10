package com.hanumapp.ckp

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

class CoinVloNotificationListener : NotificationListenerService() {

	companion object {
		private const val FLUTTER_PREFS = "FlutterSharedPreferences"
		private const val KEY_ENABLED = "flutter.notif_tx_reader_enabled"
		private const val KEY_SMS_ENABLED = "flutter.notif_tx_reader_sms_enabled"
		private const val KEY_LANGUAGE = "flutter.app_language"
		private const val QUEUE_PREFS = "CoinVloPendingNotifs"
		private const val KEY_ITEMS = "items"
		private const val SUGGESTION_CHANNEL_ID = "tx_suggestions"

		@Volatile
		var liveCallback: ((Map<String, Any>) -> Unit)? = null

		private val mainHandler = Handler(Looper.getMainLooper())
		private var lastDedupKey: String? = null
		private var lastDedupAtMs: Long = 0L

		private val FINANCE_PACKAGES = mapOf(
			"com.gojek.app" to "GoPay",
			"com.gopay.app" to "GoPay",
			"ovo.id" to "OVO",
			"id.dana" to "DANA",
			"com.shopee.id" to "ShopeePay",
			"com.shopeepay.id" to "ShopeePay",
			"com.bca" to "BCA",
			"com.bca.mybca.omni.android" to "myBCA",
			"id.bmri.livin" to "Livin Mandiri",
			"id.co.bri.brimo" to "BRImo",
			"src.com.bni" to "BNI",
			"id.bni.wondr" to "wondr BNI",
			"id.co.cimbniaga.mobile.android" to "OCTO Mobile",
			"com.btpn.dc" to "Jenius",
			"id.co.bankbkemobile.digitalbank" to "SeaBank",
			"com.jago.digitalBanking" to "Bank Jago",
			"com.bcadigital.blu" to "blu BCA",
			"com.telkom.mwallet" to "LinkAja",
			"com.grabtaxi.passenger" to "Grab",
			"com.paypal.android.p2pmobile" to "PayPal",
			"com.transferwise.android" to "Wise",
			"com.revolut.revolut" to "Revolut",
			"com.google.android.apps.walletnfcrel" to "Google Wallet"
		)

		private val SMS_PACKAGES = setOf(
			"com.google.android.apps.messaging",
			"com.android.mms",
			"com.samsung.android.messaging"
		)

		fun drainQueue(context: Context): List<Map<String, Any>> {
			val prefs = context.getSharedPreferences(QUEUE_PREFS, Context.MODE_PRIVATE)
			val raw = prefs.getString(KEY_ITEMS, "[]") ?: "[]"
			prefs.edit().remove(KEY_ITEMS).apply()

			val arr = try { JSONArray(raw) } catch (_: Exception) { return emptyList() }
			val out = mutableListOf<Map<String, Any>>()
			for (i in 0 until arr.length()) {
				val obj = arr.optJSONObject(i) ?: continue
				out.add(
					mapOf(
						"id" to obj.optString("id"),
						"package" to obj.optString("package"),
						"appName" to obj.optString("appName"),
						"title" to obj.optString("title"),
						"body" to obj.optString("body"),
						"timestamp" to obj.optLong("timestamp")
					)
				)
			}
			return out
		}
	}

	override fun onNotificationPosted(sbn: StatusBarNotification?) {
		if (sbn == null) return
		val pkg = sbn.packageName ?: return
		if (pkg == applicationContext.packageName) return
		if (sbn.isOngoing) return

		val notification = sbn.notification ?: return
		if ((notification.flags and Notification.FLAG_GROUP_SUMMARY) != 0) return

		val flutterPrefs = getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
		if (!flutterPrefs.getBoolean(KEY_ENABLED, false)) return

		val isFinanceApp = FINANCE_PACKAGES.containsKey(pkg)
		// Messaging apps are only read when the user turned on SMS detection.
		val isSmsApp = SMS_PACKAGES.contains(pkg) &&
			flutterPrefs.getBoolean(KEY_SMS_ENABLED, false)
		if (!isFinanceApp && !isSmsApp) return

		val extras = notification.extras ?: return
		val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString()?.trim() ?: ""
		val bigText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString()?.trim()
		val bodyText = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString()?.trim() ?: ""
		val body = if (!bigText.isNullOrEmpty() && bigText.length >= bodyText.length) bigText else bodyText
		val combined = "$title\n$body".trim()
		if (combined.isEmpty()) return

		val lower = combined.lowercase()
		// Quick pre-filter so OTPs/promos never queue or wake anything.
		if (lower.contains("otp") ||
			lower.contains("kode verifikasi") ||
			lower.contains("jangan bagikan") ||
			lower.contains("promo") ||
			lower.contains("diskon") ||
			lower.contains("cashback hingga")
		) {
			return
		}
		val hasTxCue = listOf(
			"berhasil", "sukses", "pembayaran", "transaksi", "transfer",
			"qris", "debit", "kredit", "diterima", "top up", "paid", "payment",
			"received", "debited", "credited", "spent"
		).any { lower.contains(it) }
		val hasAmount = Regex("""\d[\d.,]{2,}""").containsMatchIn(combined)
		if (!hasTxCue || !hasAmount) return
		if (isSmsApp && !lower.contains("rp") && !lower.contains("idr") && !lower.contains("usd") && !lower.contains("debit") && !lower.contains("kredit")) {
			return
		}

		val now = System.currentTimeMillis()
		val dedupKey = "$pkg|$title|$body"
		if (dedupKey == lastDedupKey && (now - lastDedupAtMs) < 180_000L) {
			return
		}
		lastDedupKey = dedupKey
		lastDedupAtMs = now

		val appName = FINANCE_PACKAGES[pkg] ?: resolveAppLabel(pkg)
		val itemId = "ntx_${UUID.randomUUID()}"
		val timestamp = if (sbn.postTime > 0) sbn.postTime else now

		val live = liveCallback
		if (live != null) {
			val payload = mapOf<String, Any>(
				"id" to itemId,
				"package" to pkg,
				"appName" to appName,
				"title" to title,
				"body" to body,
				"timestamp" to timestamp
			)
			mainHandler.post { live.invoke(payload) }
			return
		}

		// App process isn't attached to a FlutterEngine: store into native queue
		// for drain on next open, and post a non-intrusive tap-to-review notification.
		appendToQueue(itemId, pkg, appName, title, body, timestamp)
		showColdBackgroundAlert(appName, flutterPrefs.getString(KEY_LANGUAGE, null))
	}

	private fun resolveAppLabel(pkg: String): String {
		return try {
			val ai = packageManager.getApplicationInfo(pkg, 0)
			packageManager.getApplicationLabel(ai).toString()
		} catch (_: Exception) {
			pkg
		}
	}

	private fun appendToQueue(
		id: String,
		pkg: String,
		appName: String,
		title: String,
		body: String,
		timestamp: Long
	) {
		val prefs = getSharedPreferences(QUEUE_PREFS, Context.MODE_PRIVATE)
		val raw = prefs.getString(KEY_ITEMS, "[]") ?: "[]"
		val arr = try { JSONArray(raw) } catch (_: Exception) { JSONArray() }
		val item = JSONObject().apply {
			put("id", id)
			put("package", pkg)
			put("appName", appName)
			put("title", title)
			put("body", body)
			put("timestamp", timestamp)
		}
		arr.put(item)
		// Keep at most the latest 50 notifications
		val trimmed = JSONArray()
		val start = maxOf(0, arr.length() - 50)
		for (i in start until arr.length()) {
			trimmed.put(arr.get(i))
		}
		prefs.edit().putString(KEY_ITEMS, trimmed.toString()).apply()
	}

	// The alert never repeats the bank's text: lock screens would show amounts.
	private fun showColdBackgroundAlert(appName: String, language: String?) {
		val indonesian = (language ?: java.util.Locale.getDefault().language) == "id"
		val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
		if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
			val channel = NotificationChannel(
				SUGGESTION_CHANNEL_ID,
				if (indonesian) "Saran Transaksi" else "Transaction Suggestions",
				NotificationManager.IMPORTANCE_DEFAULT
			).apply {
				description = if (indonesian) {
					"Ajakan untuk meninjau dan mencatat transaksi bank/e-wallet yang terdeteksi"
				} else {
					"Prompts to review and log detected bank/e-wallet transactions"
				}
			}
			nm.createNotificationChannel(channel)
		}
		val openIntent = Intent(this, MainActivity::class.java).apply {
			flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
		}
		val pi = PendingIntent.getActivity(
			this,
			3100,
			openIntent,
			PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
		)
		val notif = NotificationCompat.Builder(this, SUGGESTION_CHANNEL_ID)
			.setSmallIcon(R.drawable.ic_stat_coinvlo)
			.setContentTitle(if (indonesian) "CoinVlo · Catat dari $appName?" else "CoinVlo · Log from $appName?")
			.setContentText(if (indonesian) "Ketuk untuk meninjau transaksi ini" else "Tap to review this transaction")
			.setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
			.setAutoCancel(true)
			.setContentIntent(pi)
			.build()
		nm.notify((System.currentTimeMillis() % 10000).toInt() + 3000, notif)
	}
}

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    hide Message;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/chat_memory.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/notification_tx_parser.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/quick_reply_notification_service.dart';
import 'package:catatan_keuangan_pintar/services/transaction_recorder.dart';

/// Coordinates on-device reading of incoming bank/e-wallet payment
/// notifications on Android, deduplication, SQLite suggestion queueing,
/// and 1-tap Confirm/Dismiss actions.
class DetectedTransactionService {
  DetectedTransactionService._();
  static final DetectedTransactionService instance =
      DetectedTransactionService._();

  static const String prefEnabledKey = 'notif_tx_reader_enabled';

  /// Reading bank SMS notifications is a separate, explicit opt-in.
  static const String prefSmsKey = 'notif_tx_reader_sms_enabled';
  static const String saveActionId = 'save_detected_tx';
  static const String dismissActionId = 'dismiss_detected_tx';
  static const String suggestionChannelId = 'tx_suggestions';

  static const MethodChannel _channel = MethodChannel(
    'com.hanumapp.ckp/notif_reader',
  );
  static const _uuid = Uuid();

  final ValueNotifier<List<DetectedTransaction>> pending = ValueNotifier(
    <DetectedTransaction>[],
  );
  bool _initialized = false;

  bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  int _notificationIdFor(String detectedId) =>
      3000 + (detectedId.hashCode & 0x7FFF);

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onNotificationDetected' && call.arguments is Map) {
        await ingestRawNotification(call.arguments as Map);
      }
    });

    try {
      await DBService.instance.pruneDetectedTransactions();
    } catch (_) {}
    await refreshPending();
    if (await isEnabled()) {
      await syncFromNativeQueue();
    }
  }

  Future<bool> isSmsEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(prefSmsKey) ?? false;
  }

  /// The native listener reads this same preference file, so no channel call
  /// is needed.
  Future<void> setSmsEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefSmsKey, enabled);
  }

  Future<void> refreshPending() async {
    try {
      pending.value = await DBService.instance.getPendingDetectedTransactions();
    } catch (_) {}
  }

  Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(prefEnabledKey) ?? false;
  }

  Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefEnabledKey, enabled);
    try {
      await _channel.invokeMethod('setEnabled', {'enabled': enabled});
    } catch (_) {}
    if (enabled) {
      await syncFromNativeQueue();
    }
  }

  Future<bool> isPermissionGranted() async {
    if (!isSupportedPlatform) return false;
    try {
      final res = await _channel.invokeMethod<bool>('isPermissionGranted');
      return res ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openPermissionSettings() async {
    if (!isSupportedPlatform) return;
    try {
      await _channel.invokeMethod('openPermissionSettings');
    } catch (_) {}
  }

  Future<void> syncFromNativeQueue() async {
    if (!isSupportedPlatform) return;
    try {
      final items = await _channel.invokeListMethod<dynamic>(
        'drainPendingNotifications',
      );
      if (items == null || items.isEmpty) return;
      for (final raw in items) {
        if (raw is Map) {
          await ingestRawNotification(raw, notify: true);
        }
      }
    } catch (_) {}
  }

  /// Parses, deduplicates, stores, and optionally fires a 1-tap suggestion
  /// notification for a single native notification payload.
  Future<DetectedTransaction?> ingestRawNotification(
    Map<dynamic, dynamic> raw, {
    bool notify = true,
  }) async {
    final pkg = raw['package']?.toString() ?? '';
    final appName = raw['appName']?.toString() ?? '';
    final title = raw['title']?.toString() ?? '';
    final body = raw['body']?.toString() ?? '';
    final tsMs = (raw['timestamp'] as num?)?.toInt();
    final detectedAt = tsMs != null && tsMs > 0
        ? DateTime.fromMillisecondsSinceEpoch(tsMs)
        : DateTime.now();

    final parsed = parseBankNotification(
      packageName: pkg,
      appName: appName,
      title: title,
      body: body,
    );
    if (parsed == null) return null;

    // Auto-match account locally (also usable when pairing a top-up leg).
    String? suggestedCategory;
    String? suggestedAccountId;
    try {
      final hintText = parsed.merchant?.isNotEmpty == true
          ? '${parsed.merchant} ${parsed.amount.toStringAsFixed(0)}'
          : '$title $body';
      final memory = await ChatMemoryStore.instance.memory();
      final habit = memory.guess(hintText);
      suggestedCategory = habit.category;
      if (suggestedCategory == null || suggestedCategory.isEmpty) {
        final txParsed = await ParserService.instance.parseText(hintText);
        suggestedCategory = txParsed?.category;
      }
      // Stored names are the catalog's language-neutral ones; the UI
      // translates them.
      suggestedCategory ??= parsed.isIncome ? 'Other Income' : 'Other';

      final accounts = await DBService.instance.getAccounts();
      final activeGroup = ActiveSpace.instance.groupId.value;
      final scopedAccounts = accounts.where((a) {
        if (activeGroup != null) {
          return a.scope == 'group' && a.groupId == activeGroup;
        }
        return a.scope == 'personal' || a.groupId == null;
      }).toList();

      if (habit.accountId != null &&
          scopedAccounts.any((a) => a.id == habit.accountId)) {
        suggestedAccountId = habit.accountId;
      } else {
        final appLow = parsed.sourceApp.toLowerCase();
        for (final acc in scopedAccounts) {
          final accLow = acc.name.toLowerCase();
          if (accLow.contains(appLow) || appLow.contains(accLow)) {
            suggestedAccountId = acc.id;
            break;
          }
        }
      }
    } catch (_) {}

    // Auto-pair top-up / transfer across two different bank/e-wallet apps
    // (e.g. BCA debit Rp 200k + GoPay top-up Rp 200k within 5 minutes -> single Transfer).
    final pairCandidate = await DBService.instance
        .findPairablePendingDetectedTransaction(
          amount: parsed.amount,
          incomingIsIncome: parsed.isIncome,
          sourceApp: parsed.sourceApp,
          around: detectedAt,
        );
    if (pairCandidate != null) {
      final fromApp = parsed.isIncome
          ? pairCandidate.sourceApp
          : parsed.sourceApp;
      final toApp = parsed.isIncome
          ? parsed.sourceApp
          : pairCandidate.sourceApp;
      final fromAccId = parsed.isIncome
          ? pairCandidate.suggestedAccountId
          : suggestedAccountId;
      final toAccId = parsed.isIncome
          ? suggestedAccountId
          : pairCandidate.suggestedAccountId;

      final paired = pairCandidate.copyWith(
        sourceApp: '$fromApp → $toApp',
        isIncome: false,
        type: 'transfer',
        suggestedCategory: 'Transfer',
        suggestedAccountId: fromAccId,
        pairAccountId: toAccId,
        pairSourceApp: toApp,
        merchant: tr(
          'Top up / Transfer ($fromApp → $toApp)',
          'Top up / Transfer ($fromApp → $toApp)',
        ),
      );
      await DBService.instance.insertDetectedTransaction(paired);
      await refreshPending();
      if (notify) {
        unawaited(_showSuggestionNotification(paired).catchError((_) {}));
      }
      return paired;
    }

    final isDup = await DBService.instance.hasRecentDetectedOrSavedDuplicate(
      amount: parsed.amount,
      around: detectedAt,
    );
    if (isDup) return null;

    final id = raw['id']?.toString().isNotEmpty == true
        ? raw['id'].toString()
        : 'ntx_${_uuid.v4()}';

    final item = DetectedTransaction(
      id: id,
      sourcePackage: pkg,
      sourceApp: parsed.sourceApp,
      rawTitle: title,
      rawBody: body,
      amount: parsed.amount,
      currency: parsed.currency,
      isIncome: parsed.isIncome,
      type: parsed.type,
      suggestedCategory: suggestedCategory,
      suggestedAccountId: suggestedAccountId,
      merchant: parsed.merchant,
      status: 'pending',
      detectedAt: detectedAt,
    );

    await DBService.instance.insertDetectedTransaction(item);
    await refreshPending();

    if (notify) {
      unawaited(_showSuggestionNotification(item).catchError((_) {}));
    }
    return item;
  }

  Future<void> _showSuggestionNotification(DetectedTransaction item) async {
    await QuickReplyNotificationService.instance.ensurePluginInitialized();
    final plugin = QuickReplyNotificationService.instance.plugin;

    final isTransfer = item.type == 'transfer';
    final sign = isTransfer ? '⇄ ' : (item.isIncome ? '+' : '-');
    final amountStr = formatCurrency(item.amount, currencyCode: item.currency);
    final parts = <String>[
      '$sign$amountStr',
      if (item.merchant != null && item.merchant!.isNotEmpty) item.merchant!,
      if (!isTransfer &&
          item.suggestedCategory != null &&
          item.suggestedCategory!.isNotEmpty)
        item.suggestedCategory!,
    ];

    final title = isTransfer
        ? tr(
            'Catat transfer ${item.sourceApp}?',
            'Log transfer ${item.sourceApp}?',
          )
        : tr(
            'Catat transaksi dari ${item.sourceApp}?',
            'Log transaction from ${item.sourceApp}?',
          );
    final body = parts.join(' · ');

    final androidDetails = AndroidNotificationDetails(
      suggestionChannelId,
      tr('Saran Transaksi Otomatis', 'Auto-Detected Suggestions'),
      channelDescription: tr(
        'Saran pencatatan transaksi dari notifikasi bank dan e-wallet',
        'Suggestions to log detected bank and e-wallet notifications',
      ),
      importance: Importance.high,
      priority: Priority.high,
      // Amounts and merchants stay off the lock screen.
      visibility: NotificationVisibility.private,
      styleInformation: BigTextStyleInformation(body),
      actions: [
        AndroidNotificationAction(
          saveActionId,
          tr('Simpan', 'Save'),
          showsUserInterface: false,
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          dismissActionId,
          tr('Abaikan', 'Dismiss'),
          showsUserInterface: false,
          cancelNotification: true,
        ),
      ],
    );

    await plugin.show(
      _notificationIdFor(item.id),
      title,
      body,
      NotificationDetails(android: androidDetails),
      payload: jsonEncode({
        'type': suggestionChannelId,
        'detected_id': item.id,
      }),
    );
  }

  /// Confirms and saves a detected suggestion into the CoinVlo ledger.
  Future<bool> acceptSuggestion(
    String id, {
    double? amount,
    String? category,
    String? accountId,
    String? pairAccountId,
    String? description,
    String? groupId,
  }) async {
    final item = await DBService.instance.getDetectedTransactionById(id);
    if (item == null || item.status != 'pending') return false;

    final resolvedGroup = groupId ?? ActiveSpace.instance.groupId.value;
    final resolvedAmount = amount ?? item.amount;
    final now = DateTime.now();
    final scope = resolvedGroup == null ? 'personal' : 'group';

    if (item.type == 'transfer') {
      final fromAccId = accountId ?? item.suggestedAccountId;
      final toAccId = pairAccountId ?? item.pairAccountId;
      final fromLabel = item.sourceApp.split('→').first.trim();
      final toLabel =
          item.pairSourceApp ??
          (item.sourceApp.contains('→')
              ? item.sourceApp.split('→').last.trim()
              : tr('Dompet', 'Wallet'));
      final baseNote = (description != null && description.trim().isNotEmpty)
          ? description.trim()
          : (item.merchant ??
                '${tr('Transfer', 'Transfer')} ${item.sourceApp}');

      final transferId = _uuid.v4(); // links the two halves
      final transferOut = TransactionModel(
        transferId: transferId,
        id: 'tx_${_uuid.v4()}',
        amount: resolvedAmount,
        currency: item.currency,
        category: 'Transfer',
        description: '$baseNote (${tr('ke', 'to')} $toLabel)',
        date: item.detectedAt,
        createdAt: now,
        isIncome: false,
        type: 'transfer_out',
        accountId: fromAccId,
        scope: scope,
        groupId: resolvedGroup,
      );
      final transferIn = TransactionModel(
        transferId: transferId,
        id: 'tx_${_uuid.v4()}',
        amount: resolvedAmount,
        currency: item.currency,
        category: 'Transfer',
        description: '$baseNote (${tr('dari', 'from')} $fromLabel)',
        date: item.detectedAt,
        createdAt: now,
        isIncome: true,
        type: 'transfer_in',
        accountId: toAccId,
        scope: scope,
        groupId: resolvedGroup,
      );

      await TransactionRecorder.record(transferOut);
      await TransactionRecorder.record(transferIn);
      await DBService.instance.markDetectedTransactionSaved(id, transferOut.id);
      await refreshPending();
      try {
        await QuickReplyNotificationService.instance.plugin.cancel(
          _notificationIdFor(id),
        );
      } catch (_) {}
      return true;
    }

    final txId = 'tx_${_uuid.v4()}';
    final desc = (description != null && description.trim().isNotEmpty)
        ? description.trim()
        : (item.merchant != null && item.merchant!.isNotEmpty
              ? '${item.merchant} (${item.sourceApp})'
              : '${tr('Dari', 'From')} ${item.sourceApp}');

    final tx = TransactionModel(
      id: txId,
      amount: resolvedAmount,
      currency: item.currency,
      category: category ?? item.suggestedCategory,
      description: desc,
      date: item.detectedAt,
      createdAt: now,
      isIncome: item.isIncome,
      type: item.type,
      accountId: accountId ?? item.suggestedAccountId,
      scope: scope,
      groupId: resolvedGroup,
    );

    await TransactionRecorder.record(tx);
    await DBService.instance.markDetectedTransactionSaved(id, tx.id);
    await refreshPending();

    try {
      await QuickReplyNotificationService.instance.plugin.cancel(
        _notificationIdFor(id),
      );
    } catch (_) {}
    return true;
  }

  Future<void> dismissSuggestion(String id) async {
    await DBService.instance.markDetectedTransactionDismissed(id);
    await refreshPending();
    try {
      await QuickReplyNotificationService.instance.plugin.cancel(
        _notificationIdFor(id),
      );
    } catch (_) {}
  }

  Future<void> dismissAll() async {
    final current = [...pending.value];
    await DBService.instance.dismissAllDetectedTransactions();
    await refreshPending();
    for (final item in current) {
      try {
        await QuickReplyNotificationService.instance.plugin.cancel(
          _notificationIdFor(item.id),
        );
      } catch (_) {}
    }
  }
}

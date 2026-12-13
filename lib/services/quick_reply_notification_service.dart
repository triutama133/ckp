import 'dart:async';
import 'dart:convert';
import 'package:flutter/widgets.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    hide Message;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_command_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_logic.dart';
import 'package:catatan_keuangan_pintar/services/chat_memory.dart';
import 'package:catatan_keuangan_pintar/services/chat_qa_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/detected_transaction_service.dart';
import 'package:catatan_keuangan_pintar/services/feature_visibility.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_utils.dart'
    show parseAmount;
import 'package:catatan_keuangan_pintar/services/report_export_service.dart';
import 'package:catatan_keuangan_pintar/services/supabase_init.dart';
import 'package:catatan_keuangan_pintar/services/transaction_recorder.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_card_codec.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_cards.dart';

@pragma('vm:entry-point')
void coinVloBackgroundNotificationResponse(NotificationResponse response) {
  unawaited(
    QuickReplyNotificationService.instance.handleNotificationResponse(response),
  );
}

class QuickReplyResult {
  final String replyText;
  final bool saved;
  final int savedCount;

  /// Ids of the transactions this reply created, so the caller can offer Undo.
  final List<String> savedIds;

  const QuickReplyResult({
    required this.replyText,
    this.saved = false,
    this.savedCount = 0,
    this.savedIds = const [],
  });
}

/// Provides a WhatsApp-style Direct Reply notification so users can log
/// transactions or query balances/budgets directly from the notification shade
/// or lock screen without opening the full app.
class QuickReplyNotificationService {
  QuickReplyNotificationService._();
  static final QuickReplyNotificationService instance =
      QuickReplyNotificationService._();

  static const int notificationId = 2001;
  static const String channelId = 'quick_chat_log';
  static const String actionId = 'quick_log_reply';
  static const String categoryId = 'quick_chat_log';
  static const String prefEnabledKey = 'quick_log_notification_enabled';

  final FlutterLocalNotificationsPlugin plugin =
      FlutterLocalNotificationsPlugin();
  final _uuid = const Uuid();

  bool _pluginInitialized = false;
  bool _bootstrapped = false;

  /// Callback for regular notification taps (not inline Direct Reply).
  Future<void> Function(NotificationResponse response)? onNonReplyTap;

  static InitializationSettings buildInitializationSettings() {
    const androidSettings = AndroidInitializationSettings(
      '@drawable/ic_stat_coinvlo',
    );
    final iosSettings = DarwinInitializationSettings(
      // Asked later (PushService.requestPermissionIfNeeded), not at launch.
      requestAlertPermission: false,
      requestBadgePermission: false,
      requestSoundPermission: false,
      notificationCategories: [
        DarwinNotificationCategory(
          categoryId,
          actions: [
            DarwinNotificationAction.text(
              actionId,
              tr('Balas / Catat', 'Reply / Record'),
              buttonTitle: tr('Kirim', 'Send'),
              placeholder: tr(
                'makan siang 35rb / saldo bca?',
                'lunch 15 / balance?',
              ),
            ),
          ],
        ),
      ],
    );
    return InitializationSettings(android: androidSettings, iOS: iosSettings);
  }

  Future<void> ensurePluginInitialized() async {
    if (_pluginInitialized) return;
    await plugin.initialize(
      buildInitializationSettings(),
      onDidReceiveNotificationResponse: handleNotificationResponse,
      onDidReceiveBackgroundNotificationResponse:
          coinVloBackgroundNotificationResponse,
    );
    await plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(
          AndroidNotificationChannel(
            channelId,
            tr('Chat Cepat Notifikasi', 'Quick Chat Notification'),
            description: tr(
              'Catat transaksi langsung dari notifikasi seperti balas chat',
              'Log transactions straight from a WhatsApp-style notification reply',
            ),
            importance: Importance.low,
            playSound: false,
            enableVibration: false,
          ),
        );
    _pluginInitialized = true;
  }

  Future<bool> isEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(prefEnabledKey) ?? false;
  }

  Future<void> setEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefEnabledKey, enabled);
    if (enabled) {
      await showQuickLogNotification();
    } else {
      await cancelQuickLogNotification();
    }
  }

  Future<void> syncNotificationVisibilityIfEnabled() async {
    if (await isEnabled()) {
      await showQuickLogNotification();
    }
  }

  Future<void> showQuickLogNotification({String? statusLine}) async {
    await ensurePluginInitialized();

    var spaceLabel = tr('Pribadi', 'Personal');
    final gid = ActiveSpace.instance.groupId.value;
    if (gid != null && gid.isNotEmpty) {
      try {
        final groups = await DBService.instance.getGroups();
        final match = groups.where((g) => g.id == gid).firstOrNull;
        if (match != null && match.name.trim().isNotEmpty) {
          spaceLabel = match.name.trim();
        }
      } catch (_) {}
    }

    final title = 'CoinVlo Chat · $spaceLabel';
    final body =
        statusLine ??
        tr(
          'Balas di sini untuk catat transaksi atau tanya saldo & budget (mis. "kopi 25rb").',
          'Reply here to log a transaction or ask balances/budgets (e.g. "coffee 5").',
        );

    final androidDetails = AndroidNotificationDetails(
      channelId,
      tr('Chat Cepat Notifikasi', 'Quick Chat Notification'),
      channelDescription: tr(
        'Catat transaksi langsung dari notifikasi seperti balas chat',
        'Log transactions straight from a WhatsApp-style notification reply',
      ),
      importance: Importance.low,
      priority: Priority.defaultPriority,
      ongoing: true,
      onlyAlertOnce: true,
      playSound: false,
      enableVibration: false,
      styleInformation: BigTextStyleInformation(body),
      actions: [
        AndroidNotificationAction(
          actionId,
          tr('Balas / Catat', 'Reply / Log'),
          showsUserInterface: false,
          cancelNotification: false,
          allowGeneratedReplies: true,
          inputs: [
            AndroidNotificationActionInput(
              label: tr(
                'Contoh: makan siang 35rb / saldo bca?',
                'Example: lunch 15 / remaining budget?',
              ),
            ),
          ],
        ),
      ],
    );

    final iosDetails = DarwinNotificationDetails(
      categoryIdentifier: categoryId,
      presentAlert: statusLine != null,
      presentBanner: statusLine != null,
      presentSound: false,
    );

    await plugin.show(
      notificationId,
      title,
      body,
      NotificationDetails(android: androidDetails, iOS: iosDetails),
      payload: jsonEncode({'type': categoryId}),
    );
  }

  Future<void> cancelQuickLogNotification() async {
    await ensurePluginInitialized();
    await plugin.cancel(notificationId);
  }

  Future<void> handleNotificationResponse(NotificationResponse response) async {
    if (response.actionId == DetectedTransactionService.saveActionId ||
        response.actionId == DetectedTransactionService.dismissActionId) {
      try {
        await ensureBootstrapped();
        final payload = response.payload;
        if (payload != null && payload.isNotEmpty) {
          final data = jsonDecode(payload) as Map<String, dynamic>;
          final detectedId = data['detected_id']?.toString();
          if (detectedId != null && detectedId.isNotEmpty) {
            if (response.actionId == DetectedTransactionService.saveActionId) {
              await DetectedTransactionService.instance.acceptSuggestion(
                detectedId,
              );
            } else {
              await DetectedTransactionService.instance.dismissSuggestion(
                detectedId,
              );
            }
          }
        }
      } catch (e) {
        debugPrint('⚠️ Suggestion notification action failed: $e');
      }
      return;
    }

    if (response.actionId == actionId) {
      final raw = (response.input ?? '').trim();
      if (raw.isEmpty) return;
      try {
        final result = await processReplyText(raw);
        await showQuickLogNotification(statusLine: result.replyText);
      } catch (e) {
        debugPrint('⚠️ Quick reply processing failed: $e');
        await showQuickLogNotification(
          statusLine: tr(
            'Gagal memproses input. Coba buka CoinVlo.',
            'Could not process input. Try opening CoinVlo.',
          ),
        );
      }
      return;
    }

    await onNonReplyTap?.call(response);
  }

  /// Ensures storage, prefs, localization, currency, and parser work even when
  /// invoked from a background notification isolate before UI startup.
  Future<void> ensureBootstrapped() async {
    if (_bootstrapped) return;
    WidgetsFlutterBinding.ensureInitialized();
    try {
      if (!dotenv.isInitialized) {
        await dotenv.load(fileName: '.env.client');
      }
    } catch (_) {}

    try {
      Supabase.instance.client;
    } catch (_) {
      try {
        await initSupabase();
      } catch (_) {}
    }

    await FeatureVisibility.instance.load();
    await ActiveSpace.instance.load();
    await LocaleService.instance.load();
    await CurrencyService.instance.load();
    await DBService.instance.database;
    await ParserService.instance.reloadCustomCategories();
    _bootstrapped = true;
  }

  /// Processes a single quick-reply chat line headlessly, saving transactions
  /// and persisting both user & bot messages to SQLite so ChatScreen shows them.
  Future<QuickReplyResult> processReplyText(
    String rawText, {
    String? groupId,
  }) async {
    await ensureBootstrapped();
    _turnMessageIds.clear();

    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      return QuickReplyResult(replyText: tr('Pesan kosong.', 'Empty message.'));
    }

    final String? targetGroupId = groupId ?? ActiveSpace.instance.groupId.value;
    final now = DateTime.now();
    final userMsgId = 'qr_${_uuid.v4()}';

    final userMsg = Message(
      id: userMsgId,
      text: trimmed,
      createdAt: now,
      isSystem: false,
      groupId: targetGroupId,
      userId: AuthService.instance.userId,
    );
    await DBService.instance.insertMessage(userMsg);
    _turnMessageIds.add(userMsgId);
    if (targetGroupId != null) {
      unawaited(AutoSyncService.instance.syncMessage(userMsg));
    }

    // 1. Check follow-up edits on the most recent transaction in this pocket
    final edit = parseFollowUpEdit(trimmed);
    if (edit != null) {
      final editReply = await _applyFollowUpEdit(
        edit,
        targetGroupId: targetGroupId,
      );
      if (editReply != null) {
        await _saveSystemMessage(editReply, groupId: targetGroupId);
        return QuickReplyResult(replyText: editReply, saved: true);
      }
    }

    // 2. Parse full intent (commands / query / summary / create / delete)
    final intent = await ParserService.instance.parseIntent(
      trimmed,
      groupId: targetGroupId,
    );
    final intentName = intent['intent']?.toString();

    final cmdRes = await ChatCommandService.executeCommand(
      intent,
      groupId: targetGroupId,
      messageId: userMsgId,
    );
    if (cmdRes.handled) {
      final primaryTx = cmdRes.transactions.length == 1
          ? cmdRes.transactions.first
          : null;
      await _saveSystemMessage(
        cmdRes.replyText,
        groupId: targetGroupId,
        tx: primaryTx,
        card: primaryTx == null ? null : SavedCardData(tx: primaryTx),
      );
      return QuickReplyResult(
        replyText: cmdRes.replyText,
        saved:
            cmdRes.transactions.isNotEmpty ||
            intentName == 'gold' ||
            intentName == 'recurring',
        savedCount: cmdRes.transactions.length,
        savedIds: [for (final t in cmdRes.transactions) t.id],
      );
    }

    if (intentName == 'report') {
      final period = intent['period'] as Map<String, dynamic>?;
      final start =
          (period?['start'] as DateTime?) ?? DateTime(now.year, now.month, 1);
      final end =
          (period?['end'] as DateTime?) ??
          DateTime(
            now.year,
            now.month + 1,
            1,
          ).subtract(const Duration(milliseconds: 1));
      final label = (period?['label'] as String?)?.trim().isNotEmpty == true
          ? localizedPeriodLabel(period!['label'] as String)
          : tr('bulan ini', 'this month');
      final format = intent['format']?.toString() == 'csv' ? 'csv' : 'pdf';
      final categoryFilter = intent['category']?.toString();
      final result = await ReportExportService.instance.generateReportForPeriod(
        start: start,
        end: end,
        periodLabel: label,
        groupId: targetGroupId,
        format: format,
        categoryFilter: categoryFilter,
      );
      final text = tr(
        '📄 Laporan ${format.toUpperCase()} ($label) siap! Buka Chat CoinVlo untuk bagikan PDF (${result.txCount} transaksi).',
        '📄 ${format.toUpperCase()} report ($label) ready! Open CoinVlo Chat to share (${enCount(result.txCount, 'transaction')}).',
      );
      await _saveSystemMessage(
        text,
        groupId: targetGroupId,
        card: PdfReportCardData(
          title: result.title,
          periodLabel: result.periodLabel,
          spaceLabel: result.spaceLabel,
          filePath: result.file.path,
          format: result.format,
          txCount: result.txCount,
          income: result.income,
          expense: result.expense,
          categoryFilter: result.categoryFilter,
          startIso: result.start.toIso8601String(),
          endIso: result.end.toIso8601String(),
          groupId: result.groupId,
        ),
      );
      return QuickReplyResult(replyText: text);
    }

    if (intentName == 'query') {
      final answer = await ChatQaService.answerQuery(
        intent,
        groupId: targetGroupId,
      );
      await _saveSystemMessage(answer.text, groupId: targetGroupId);
      return QuickReplyResult(replyText: answer.text);
    }

    if (intentName == 'summary') {
      final period = intent['period'] as Map<String, dynamic>?;
      final start =
          (period?['start'] as DateTime?) ?? DateTime(now.year, now.month, 1);
      final end =
          (period?['end'] as DateTime?) ??
          DateTime(
            now.year,
            now.month + 1,
            1,
          ).subtract(const Duration(milliseconds: 1));
      final label = (period?['label'] as String?)?.isNotEmpty == true
          ? localizedPeriodLabel(period!['label'] as String)
          : tr('bulan ini', 'this month');
      final totals = await DBService.instance.getTotalsBetween(
        start,
        end,
        groupId: targetGroupId,
      );
      final inc = (totals['income'] as num).toDouble();
      final exp = (totals['expense'] as num).toDouble();
      final bal = (totals['balance'] as num).toDouble();
      final text = tr(
        '📊 Ringkasan $label: masuk ${formatCurrency(inc)} · keluar ${formatCurrency(exp)} · saldo ${formatCurrency(bal)}',
        '📊 $label summary: in ${formatCurrency(inc)} · out ${formatCurrency(exp)} · balance ${formatCurrency(bal)}',
      );
      await _saveSystemMessage(
        text,
        groupId: targetGroupId,
        card: SummaryCardData(
          periodLabel: label,
          income: inc,
          expense: exp,
          saving: (totals['saving'] as num).toDouble(),
          investment: (totals['investment'] as num).toDouble(),
          balance: bal,
          count: (totals['count'] as num).toInt(),
        ),
      );
      return QuickReplyResult(replyText: text);
    }

    if (intentName == 'delete') {
      final safeMsg = tr(
        'Untuk keamanan, konfirmasi penghapusan transaksi di dalam aplikasi CoinVlo.',
        'For safety, please confirm transaction deletions inside the CoinVlo app.',
      );
      await _saveSystemMessage(safeMsg, groupId: targetGroupId);
      return QuickReplyResult(replyText: safeMsg);
    }

    if (intentName == 'create') {
      final parsedList =
          (intent['transactions'] as List?)?.cast<ParsedTransaction>() ?? [];
      if (parsedList.isNotEmpty) {
        final memory = await ChatMemoryStore.instance.memory();
        final savedTxs = <TransactionModel>[];

        for (final rawParsed in parsedList) {
          var p = rawParsed;
          final habit = memory.guess(p.description ?? trimmed);
          if ((p.type == 'expense' || p.type == 'income') &&
              habit.category != null) {
            p = p.copyWith(category: habit.category);
          }
          if (p.accountId == null &&
              p.goalId == null &&
              habit.accountId != null) {
            final acc = await DBService.instance.getAccount(habit.accountId!);
            if (acc != null) {
              p = p.copyWith(accountId: acc.id, accountName: acc.name);
            }
          }

          final tx = TransactionModel(
            id: _uuid.v4(),
            messageId: userMsgId,
            amount: p.amount,
            currency: p.currency ?? CurrencyService.instance.code,
            category: p.category,
            description: p.description ?? trimmed,
            date: p.date ?? now,
            createdAt: now,
            isIncome: p.isIncome,
            type: p.type,
            scope: targetGroupId != null ? 'group' : 'personal',
            groupId: targetGroupId,
            accountId: p.accountId,
            goalId: p.goalId,
          );
          await TransactionRecorder.record(tx);
          savedTxs.add(tx);
        }

        final monthTotals = await DBService.instance.getTotalsBetween(
          DateTime(now.year, now.month, 1),
          DateTime(
            now.year,
            now.month + 1,
            1,
          ).subtract(const Duration(milliseconds: 1)),
          groupId: targetGroupId,
        );
        final outMonth = (monthTotals['expense'] as num).toDouble();
        final balMonth = (monthTotals['balance'] as num).toDouble();
        final footer = tr(
          'Bulan ini · keluar ${formatCurrency(outMonth)} · saldo ${formatCurrency(balMonth)}',
          'This month · out ${formatCurrency(outMonth)} · balance ${formatCurrency(balMonth)}',
        );

        final first = savedTxs.first;
        final kindLabel = first.type == 'saving'
            ? tr('Tabungan', 'Savings')
            : first.type == 'investment'
            ? tr('Investasi', 'Investment')
            : (first.isIncome
                  ? tr('Pemasukan', 'Income')
                  : tr('Pengeluaran', 'Expense'));

        final reply = savedTxs.length == 1
            ? '${tr('✓ Tercatat', '✓ Saved')}: $kindLabel ${formatCurrency(first.amount, currencyCode: first.currency)}${first.category != null ? ' · ${first.category}' : ''}\n$footer'
            : '${tr('✓ Tercatat ${savedTxs.length} transaksi', '✓ Saved ${enCount(savedTxs.length, 'transaction')}')}\n$footer';

        await _saveSystemMessage(
          reply,
          groupId: targetGroupId,
          tx: savedTxs.length == 1 ? first : null,
          card: savedTxs.length == 1
              ? SavedCardData(tx: first, footer: footer)
              : null,
        );

        return QuickReplyResult(
          replyText: reply,
          saved: true,
          savedCount: savedTxs.length,
          savedIds: [for (final t in savedTxs) t.id],
        );
      }
    }

    final fallback = tr(
      'Nominal belum terbaca — coba balas mis. "makan siang 35rb" atau "saldo bca".',
      'Amount not recognized — reply e.g. "lunch 15" or "remaining budget".',
    );
    await _saveSystemMessage(fallback, groupId: targetGroupId);
    return QuickReplyResult(replyText: fallback);
  }

  Future<String?> _applyFollowUpEdit(
    FollowUpEdit edit, {
    String? targetGroupId,
  }) async {
    final recent = await DBService.instance.getRecentTransactions(
      1,
      groupId: targetGroupId,
    );
    if (recent.isEmpty) {
      return tr(
        'Belum ada transaksi terbaru untuk diubah.',
        'No recent transaction found to update.',
      );
    }
    final tx = recent.first;

    switch (edit.kind) {
      case FollowUpEditKind.amount:
        final amount =
            parseAmount(edit.value) ?? parseFlexibleAmount(edit.value);
        if (amount == null || amount <= 0) return null;
        await DBService.instance.updateTransactionAmount(tx.id, amount);
        return tr(
          '✓ Nominal "${tx.category ?? 'transaksi'}" diubah menjadi ${formatCurrency(amount, currencyCode: tx.currency)}.',
          '✓ Updated amount to ${formatCurrency(amount, currencyCode: tx.currency)}.',
        );
      case FollowUpEditKind.category:
        final cats = await DBService.instance.getCategories(
          groupId: targetGroupId,
          includePersonal: targetGroupId == null,
          includeGroup: targetGroupId != null,
        );
        final low = edit.value.trim().toLowerCase();
        final type = tx.isIncome ? 'income' : 'expense';
        var resolved = edit.value.trim();
        for (final c in cats) {
          if (c.type == type && c.name.toLowerCase() == low) {
            resolved = c.name;
            break;
          }
          if (c.type == type && c.name.toLowerCase().startsWith(low)) {
            resolved = c.name;
            break;
          }
        }
        await DBService.instance.updateTransactionCategory(tx.id, resolved);
        final updated = await DBService.instance.getTransactionById(tx.id);
        if (updated != null) {
          unawaited(ChatMemoryStore.instance.learnFrom(updated));
        }
        return tr(
          '✓ Kategori diubah ke $resolved.',
          '✓ Category changed to $resolved.',
        );
      case FollowUpEditKind.account:
        final accounts = await DBService.instance.getAccounts();
        final scoped = accounts.where((a) {
          if (targetGroupId != null) {
            return a.scope == 'group' && a.groupId == targetGroupId;
          }
          return a.scope == 'personal' || a.groupId == null;
        }).toList();
        final match = scoped
            .where(
              (a) => a.name.toLowerCase().contains(edit.value.toLowerCase()),
            )
            .firstOrNull;
        if (match == null) {
          return tr(
            'Akun "${edit.value}" tidak ditemukan.',
            'Account "${edit.value}" was not found.',
          );
        }
        await DBService.instance.updateTransactionEdited(
          tx,
          tx.copyWith(accountId: match.id),
        );
        return tr(
          '✓ Akun diubah ke ${match.name}.',
          '✓ Account changed to ${match.name}.',
        );
      case FollowUpEditKind.date:
        final now = DateTime.now();
        final low = edit.value.trim().toLowerCase();
        DateTime? dt;
        if (low == 'hari ini' || low == 'today') {
          dt = now;
        } else if (low == 'kemarin' || low == 'yesterday') {
          dt = now.subtract(const Duration(days: 1));
        } else if (low == 'lusa') {
          dt = now.subtract(const Duration(days: 2));
        }
        if (dt == null) return null;
        await DBService.instance.updateTransactionEdited(
          tx,
          tx.copyWith(date: dt),
        );
        return tr(
          '✓ Tanggal diubah ke ${formatLocalizedDate(dt, 'd MMM yyyy')}.',
          '✓ Date changed to ${formatLocalizedDate(dt, 'd MMM yyyy')}.',
        );
      case FollowUpEditKind.duplicate:
        final now = DateTime.now();
        final copy = TransactionModel(
          id: _uuid.v4(),
          amount: tx.amount,
          currency: tx.currency,
          category: tx.category,
          description: tx.description,
          date: now,
          createdAt: now,
          isIncome: tx.isIncome,
          type: tx.type,
          scope: tx.scope,
          groupId: targetGroupId,
          accountId: tx.accountId,
          goalId: tx.goalId,
        );
        await TransactionRecorder.record(copy);
        return tr(
          '✓ Dicatat lagi: ${copy.category ?? copy.description ?? 'Transaksi'} ${formatCurrency(copy.amount, currencyCode: copy.currency)}.',
          '✓ Duplicated: ${copy.category ?? copy.description ?? 'Transaction'} ${formatCurrency(copy.amount, currencyCode: copy.currency)}.',
        );
    }
  }

  Future<void> _saveSystemMessage(
    String text, {
    String? groupId,
    TransactionModel? tx,
    ChatCardData? card,
  }) async {
    final msg = Message(
      id: 'qr_sys_${_uuid.v4()}',
      text: text,
      createdAt: DateTime.now(),
      parsedTransaction: tx,
      isSystem: true,
      groupId: groupId,
      userId: AuthService.instance.userId,
      card: encodeCard(card),
    );
    await DBService.instance.insertMessage(msg);
    _turnMessageIds.add(msg.id);
    if (groupId != null) {
      unawaited(AutoSyncService.instance.syncMessage(msg));
    }
  }

  final List<String> _turnMessageIds = [];

  /// Chat messages (the typed line and the reply card) written by the last
  /// [processReplyText] call, so Undo can remove them along with the entry.
  List<String> get lastTurnMessageIds => List.unmodifiable(_turnMessageIds);

  /// Test helper so isolated unit tests can reset bootstrap state cleanly.
  @visibleForTesting
  void resetForTest() {
    _bootstrapped = false;
  }
}

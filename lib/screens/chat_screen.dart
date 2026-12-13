import 'package:catatan_keuangan_pintar/widgets/listening_panel.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:catatan_keuangan_pintar/screens/transaction_history_screen.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_cards.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_card_codec.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/chat_catch_up.dart';
import 'package:catatan_keuangan_pintar/services/chat_text.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_message_item.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';
import 'package:catatan_keuangan_pintar/widgets/group_encryption_card.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_bars.dart';
import 'package:catatan_keuangan_pintar/widgets/edit_parsed_dialog.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_input_bar.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_space_bar.dart';
import 'package:catatan_keuangan_pintar/widgets/quick_replies.dart';
import 'package:catatan_keuangan_pintar/services/category_catalog.dart';
import 'package:catatan_keuangan_pintar/services/parser_utils.dart'
    show parseAmount;
import 'package:catatan_keuangan_pintar/services/chat_command_service.dart';
import 'package:catatan_keuangan_pintar/services/amount_suggestions.dart';
import 'package:catatan_keuangan_pintar/services/chat_logic.dart';
import 'package:catatan_keuangan_pintar/services/chat_memory.dart';
import 'package:catatan_keuangan_pintar/services/account_suggestions.dart';
import 'package:catatan_keuangan_pintar/services/chat_qa_service.dart';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:uuid/uuid.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/detected_tx_sheet.dart';
import 'package:catatan_keuangan_pintar/widgets/statement_import_sheet.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/report_export_service.dart';
import 'package:catatan_keuangan_pintar/services/smart_suggestions_service.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/voice_service.dart';
import 'package:catatan_keuangan_pintar/services/ocr_service.dart';
import 'package:catatan_keuangan_pintar/services/share_import_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/transaction_recorder.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/fx_service.dart';
import 'package:catatan_keuangan_pintar/screens/group_settings.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ChatScreen extends HookWidget {
  const ChatScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uuid = const Uuid();
    final controller = useTextEditingController();
    final syncStream = useMemoized(
      () => Stream<(bool, int)>.periodic(
        const Duration(seconds: 3),
        (_) => (
          AutoSyncService.instance.isOnline,
          AutoSyncService.instance.pendingSyncCount,
        ),
      ).distinct(),
      const [],
    );

    // State
    final messagesState = useState<List<Message>>(<Message>[]);
    final listKey = useRef<GlobalKey<AnimatedListState>>(
      GlobalKey<AnimatedListState>(),
    );
    final scrollController = useScrollController();
    final inputScrollController = useScrollController();
    final pendingBatch = useRef<Map<String, dynamic>?>(null);
    final pendingConfirm = useRef<Map<String, dynamic>?>(null);
    final pendingDelete = useRef<Map<String, dynamic>?>(null);
    final isListening = useState(false);
    final voiceLevel = useMemoized(() => ValueNotifier<double>(0));
    final voiceText = useMemoized(() => ValueNotifier<String>(''));
    final autoConfirmTimer = useRef<Timer?>(null);
    final realtimeChannel = useRef<RealtimeChannel?>(null);
    final groupsState = useState<List<Group>>(<Group>[]);
    final selectedGroupId = useState<String?>(null);
    final quickReplies = useState<List<QuickReply>>(<QuickReply>[]);
    final habitTemplates = useState<List<HabitQuickTemplate>>([]);
    final openIouCount = useState<int>(0);
    final pendingCategory = useRef<Map<String, dynamic>?>(null);
    final pendingAmount = useRef<Map<String, dynamic>?>(null);
    final pendingEditAmount = useRef<Map<String, dynamic>?>(null);
    final lastSavedTxs = useRef<List<TransactionModel>>(<TransactionModel>[]);
    final replyTarget = useState<Map<String, dynamic>?>(null);
    final richCards = useRef<Map<String, ChatCardData>>({});
    // Cards read back from stored JSON, decoded once per message.
    final cardCache = useRef<Map<String, ChatCardData?>>({});
    ChatCardData? storedCard(Message m) => m.card == null
        ? null
        : cardCache.value.putIfAbsent(m.id, () => decodeCard(m.card));
    final batchCard = useRef<BatchCardData?>(null);

    Future<void> refreshSmartHints([String? groupOverride]) async {
      try {
        final g = groupOverride ?? selectedGroupId.value;
        final templates = await SmartSuggestionsService.instance
            .loadHabitTemplates(groupId: g, limit: 2);
        final ious = await DBService.instance.getOpenIous(groupId: g);
        if (context.mounted) {
          habitTemplates.value = templates;
          openIouCount.value = ious.length;
        }
      } catch (_) {}
    }

    // Helper: send system reply
    Future<void> sendSystemReply(
      String reply, {
      TransactionModel? tx,
      ChatCardData? card,
      String? groupId,
    }) async {
      if (!context.mounted) return;

      // Read-only cards are stored with the message (restart, other members).
      final stored =
          card ??
          (tx == null
              ? null
              : SavedCardData(
                  tx: tx,
                  footer: reply.split('\n').skip(1).join('\n').trim(),
                ));
      final sysMsg = Message(
        id: uuid.v4(),
        text: reply,
        createdAt: DateTime.now(),
        parsedTransaction: tx,
        isSystem: true,
        groupId: groupId,
        userId: AuthService.instance.userId,
        card: encodeCard(stored),
      );
      await DBService.instance.insertMessage(sysMsg);

      // Group chat is shared, including the app's replies to what you typed.
      if (groupId != null) {
        AutoSyncService.instance.syncMessage(sysMsg);
      }

      // The interactive version (buttons) lives in memory on this phone.
      if (card != null) richCards.value[sysMsg.id] = card;
      messagesState.value = [sysMsg, ...messagesState.value];
      listKey.value.currentState?.insertItem(
        0,
        duration: const Duration(milliseconds: 300),
      );

      WidgetsBinding.instance.addPostFrameCallback((_) {
        try {
          if (scrollController.hasClients) {
            scrollController.animateTo(
              0.0,
              duration: const Duration(milliseconds: 250),
              curve: Curves.easeOut,
            );
          }
        } catch (_) {}
      });
    }

    // Helper: notify group members
    Future<void> notifyGroupMembers(String groupId, String text) async {
      try {
        final rows = await Supabase.instance.client
            .from('group_members')
            .select('user_id')
            .eq('group_id', groupId)
            .eq('status', 'accepted')
            .timeout(const Duration(seconds: 2));
        if (rows is! List) return;

        final encrypted = await E2ee.isGroupEncrypted(groupId);
        final payloads = <Map<String, dynamic>>[];
        for (final r in rows) {
          final uid = (r as Map)['user_id']?.toString();
          if (uid == null || uid == AuthService.instance.userId) continue;

          payloads.add({
            'id': uuid.v4(),
            'user_id': uid,
            'title': 'Pesan baru di grup',
            // An encrypted Group never puts message text into a notification.
            'body': encrypted
                ? tr('Pesan baru', 'New message')
                : (text.length > 80 ? '${text.substring(0, 80)}...' : text),
            'type': 'chat',
            'data': {'group_id': groupId},
            'created_at': DateTime.now().toUtc().toIso8601String(),
          });
        }
        if (payloads.isNotEmpty) {
          await Supabase.instance.client
              .from('notifications')
              .insert(payloads)
              .timeout(const Duration(seconds: 2));
        }
      } catch (_) {}
    }

    // Same naming rule as the saved history: the part of the email before '@'.
    Future<String?> senderNameFor(String? uid) async {
      if (uid == null || uid.isEmpty) return null;
      try {
        final rows = await Supabase.instance.client
            .from('users')
            .select('email')
            .eq('id', uid)
            .limit(1);
        final email = rows.isNotEmpty ? rows.first['email'] as String? : null;
        if (email != null && email.contains('@')) return email.split('@').first;
      } catch (_) {}
      return uid.length > 8 ? uid.substring(0, 8) : uid;
    }

    // Helper: subscribe to realtime
    Future<void> subscribeRealtime(String? groupId) async {
      await realtimeChannel.value?.unsubscribe();
      if (groupId == null) return;

      final channel = Supabase.instance.client.channel('messages:$groupId');
      channel.onPostgresChanges(
        event: PostgresChangeEvent.insert,
        schema: 'public',
        table: 'messages',
        filter: PostgresChangeFilter(
          type: PostgresChangeFilterType.eq,
          column: 'group_id',
          value: groupId,
        ),
        callback: (payload) async {
          // Encrypted messages are opened here; one whose key has not arrived
          // is picked up by the next catch-up.
          final data = await E2ee.openRow('messages', payload.newRecord);
          if (data == null) return;
          final msgId = data['id']?.toString();
          if (msgId == null) return;

          final existsIdx = messagesState.value.indexWhere(
            (m) => m.id == msgId,
          );
          if (existsIdx != -1) return;

          final senderId = data['user_id']?.toString();
          final msg = Message(
            id: msgId,
            text: data['text']?.toString() ?? '',
            createdAt:
                DateTime.tryParse(
                  data['created_at']?.toString() ?? '',
                )?.toLocal() ??
                DateTime.now(),
            parsedTransaction: null,
            isSystem: data['is_system'] == true,
            groupId: groupId,
            userId: senderId,
            senderName: await senderNameFor(senderId),
            card: data['card']?.toString(),
          );

          await DBService.instance.insertMessage(msg);
          messagesState.value = [msg, ...messagesState.value];
          listKey.value.currentState?.insertItem(
            0,
            duration: const Duration(milliseconds: 300),
          );
        },
      );

      channel.subscribe();
      realtimeChannel.value = channel;
    }

    // The list is newest first: the chat is drawn bottom-up, so index 0 is the
    // newest message at the bottom. A new key makes the animated list start
    // over with the new length.
    void setMessages(List<Message> newestFirst) {
      messagesState.value = newestFirst.toList();
      listKey.value = GlobalKey<AnimatedListState>();
    }

    // Realtime only delivers while the app is awake. Fetch what arrived while
    // it was closed or in the background, then redraw the list.
    Future<void> catchUpMessages() async {
      final gid = selectedGroupId.value;
      if (gid == null) return;
      final added = await catchUpGroupMessages(
        gid,
        knownIds: {for (final m in messagesState.value) m.id},
        senderNameFor: senderNameFor,
      );
      if (!added || !context.mounted || selectedGroupId.value != gid) return;
      try {
        setMessages(await DBService.instance.getMessagesForGroup(gid));
      } catch (_) {}
    }

    // Reconnect realtime and refresh local messages when coming back from background
    // (including entries logged silently via Quick-Reply Notification).
    useOnAppLifecycleStateChange((previous, state) {
      if (state != AppLifecycleState.resumed) return;
      final gid = selectedGroupId.value;
      unawaited(() async {
        final list = await DBService.instance.getMessagesForGroup(gid);
        if (context.mounted && selectedGroupId.value == gid) {
          setMessages(list);
        }
        if (gid != null) {
          await subscribeRealtime(gid);
          await catchUpMessages();
        }
      }());
    });

    // Helper: determine scope based on selected group
    String _currentScope() {
      return selectedGroupId.value != null ? 'group' : 'personal';
    }

    // A foreign amount ("kopi 5 usd") becomes the main currency here, so every
    // balance, budget and report stays in one currency. What was written is
    // kept in the note and shown in the reply.
    ParsedTransaction convertForeign(ParsedTransaction p) {
      final main = CurrencyService.instance.code;
      final from = (p.currency ?? main).toUpperCase();
      if (p.fx != null || from == main.toUpperCase()) return p;
      final conv = FxService.instance.convert(p.amount, from, main, on: p.date);
      if (conv == null) return p;
      return p.copyWith(amount: conv.toAmount, currency: main, fx: conv);
    }

    // Helper: save parsed transaction
    Future<List<TransactionModel>> saveParsed(
      ParsedTransaction rawPart,
      String messageId,
      DateTime timestamp,
    ) async {
      final parsedPart = convertForeign(rawPart);
      final descLower = (parsedPart.description ?? '').toLowerCase();
      final isAssetType =
          parsedPart.type == 'saving' || parsedPart.type == 'investment';
      final withdrawalPhrases = [
        'ambil',
        'tarik',
        'cairkan',
        'withdraw',
        'ambil dari',
        'tarik dari',
      ];
      final isWithdrawal =
          isAssetType && withdrawalPhrases.any((p) => descLower.contains(p));
      final scope = _currentScope();
      final txCurrency = parsedPart.currency ?? CurrencyService.instance.code;

      if (isWithdrawal) {
        final assetOutType = '${parsedPart.type}_out';
        final assetTx = TransactionModel(
          id: uuid.v4(),
          messageId: messageId,
          amount: parsedPart.amount,
          currency: txCurrency,
          category:
              parsedPart.category ??
              (parsedPart.type == 'saving'
                  ? tr('Tabungan', 'Savings')
                  : tr('Investasi', 'Investment')),
          description: parsedPart.description,
          date: parsedPart.date ?? timestamp,
          createdAt: timestamp,
          isIncome: false,
          type: assetOutType,
          accountId: parsedPart.accountId,
          goalId: parsedPart.goalId,
          scope: scope,
          groupId: selectedGroupId.value,
        );
        await TransactionRecorder.record(assetTx);

        final cashTx = TransactionModel(
          id: uuid.v4(),
          messageId: messageId,
          amount: parsedPart.amount,
          currency: txCurrency,
          category: tr(
            'Transfer dari ${parsedPart.type}',
            'Transfer from ${parsedPart.type}',
          ),
          description: tr(
            'Transfer dari ${parsedPart.type}: ${parsedPart.description}',
            'Transfer from ${parsedPart.type}: ${parsedPart.description}',
          ),
          date: parsedPart.date ?? timestamp,
          createdAt: timestamp,
          isIncome: true,
          type: 'transfer_in',
          scope: scope,
          groupId: selectedGroupId.value,
        );
        await TransactionRecorder.record(cashTx);
        return [assetTx, cashTx];
      } else {
        final tx = TransactionModel(
          id: uuid.v4(),
          messageId: messageId,
          amount: parsedPart.amount,
          currency: txCurrency,
          category: parsedPart.category,
          description: withFxNote(parsedPart.description, parsedPart.fx),
          date: parsedPart.date ?? timestamp,
          createdAt: timestamp,
          isIncome: parsedPart.isIncome,
          type: parsedPart.type,
          // The account ("pakai BCA") and goal the parser found must be kept,
          // or the entry would not move that balance like manual entry does.
          accountId: parsedPart.accountId,
          goalId: parsedPart.goalId,
          scope: scope,
          groupId: selectedGroupId.value,
        );
        await TransactionRecorder.record(tx);
        return [tx];
      }
    }

    // Forward references: these flows call each other in cycles (answering a
    // question can re-ask it), and Dart needs declaration before use.
    late Future<void> Function(
      ParsedTransaction, {
      required String source,
      bool autoSave,
      String? messageId,
    })
    promptConfirmRef;
    late Future<ParsedTransaction?> Function(ParsedTransaction)
    showEditDialogRef;
    late String Function(List<ParsedTransaction>) batchSummaryRef;
    late Future<void> Function(String, String, DateTime) handleTextRef;
    late List<QuickReply> Function() confirmRepliesRef;
    late Future<void> Function(int) batchEditRef;

    // ---------------------------------------------------------------
    // Conversation helpers: quick replies, pending questions, learning
    // ---------------------------------------------------------------
    const learnedPrefKey = 'learned_categories';

    Future<Map<String, String>> loadLearned() async {
      try {
        final prefs = await SharedPreferences.getInstance();
        final raw = prefs.getString(learnedPrefKey);
        if (raw == null || raw.isEmpty) return {};
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        return decoded.map((k, v) => MapEntry(k, v.toString()));
      } catch (_) {
        return {};
      }
    }

    Future<void> learn(String text, String category) async {
      if (category.trim().isEmpty) return;
      try {
        final prefs = await SharedPreferences.getInstance();
        final next = learnCategory(await loadLearned(), text, category);
        await prefs.setString(learnedPrefKey, jsonEncode(next));
      } catch (_) {}
    }

    /// The user's own past choices beat the parser's guess.
    Future<ParsedTransaction> applyLearned(
      ParsedTransaction p,
      String text,
    ) async {
      if (p.type != 'expense' && p.type != 'income') return p;
      final source = p.description ?? text;
      // First the habits learned from everything this person saved, then the
      // single choices they corrected by hand.
      final habit = (await ChatMemoryStore.instance.memory()).guess(source);
      var out = p;
      final suggestion =
          habit.category ?? suggestCategory(await loadLearned(), source);
      if (suggestion != null && suggestion != out.category) {
        out = out.copyWith(category: suggestion);
      }
      // Only fill the account when the sentence did not name one, and only if
      // that account still exists.
      if (out.accountId == null && out.goalId == null) {
        final id = habit.accountId;
        if (id != null) {
          final account = await DBService.instance.getAccount(id);
          if (account != null) {
            out = out.copyWith(
              accountId: account.id,
              accountName: account.name,
            );
          }
        }
      }
      return out;
    }

    void setReplies(List<QuickReply> replies) => quickReplies.value = replies;

    void clearReplies() {
      if (quickReplies.value.isNotEmpty) quickReplies.value = <QuickReply>[];
    }

    // Re-render bubbles after a card's data changed in place.
    void refreshMessages() => messagesState.value = [...messagesState.value];

    // Re-read a transaction into every list card AND saved-transaction bubble
    // that shows it (or mark it removed when deleted).
    Future<void> refreshTx(String id) async {
      final fresh = await DBService.instance.getTransactionById(id);
      var changed = false;
      for (final c in richCards.value.values) {
        if (c is! TxListCardData) continue;
        final i = c.txs.indexWhere((t) => t.id == id);
        if (i == -1) continue;
        if (fresh == null) {
          c.txs.removeAt(i);
        } else {
          c.txs[i] = fresh;
        }
        changed = true;
      }

      if (fresh != null) {
        final idxLast = lastSavedTxs.value.indexWhere((t) => t.id == id);
        if (idxLast != -1) {
          lastSavedTxs.value[idxLast] = fresh;
        }
      } else {
        lastSavedTxs.value = lastSavedTxs.value
            .where((t) => t.id != id)
            .toList();
      }

      final msgs = [...messagesState.value];
      for (var i = 0; i < msgs.length; i++) {
        final m = msgs[i];
        // Only the bot's own card follows the entry; the user's bubble keeps
        // what they typed.
        if (!m.isSystem) continue;
        final existingCard = richCards.value[m.id] ?? storedCard(m);
        final matchesTx =
            m.parsedTransaction?.id == id ||
            (existingCard is SavedCardData && existingCard.tx.id == id);
        if (!matchesTx) continue;

        if (fresh == null) {
          final undoneCardJson = existingCard is SavedCardData ? null : m.card;
          msgs[i] = m.copyWith(
            text: tr('↩️ Transaksi dibatalkan.', '↩️ Transaction undone.'),
            card: undoneCardJson,
          );
          richCards.value.remove(m.id);
          cardCache.value.remove(m.id);
          unawaited(DBService.instance.updateMessageCard(m.id, null));
        } else {
          final prevFooter = existingCard is SavedCardData
              ? existingCard.footer
              : m.text.split('\n').skip(1).join('\n').trim();
          final updatedCard = SavedCardData(tx: fresh, footer: prevFooter);
          final encoded = encodeCard(updatedCard);
          msgs[i] = m.copyWith(parsedTransaction: fresh, card: encoded);
          if (richCards.value.containsKey(m.id)) {
            richCards.value[m.id] = updatedCard;
          }
          cardCache.value[m.id] = updatedCard;
          unawaited(DBService.instance.updateMessageCard(m.id, encoded));
        }
        changed = true;
      }
      if (changed) {
        messagesState.value = msgs;
      }
    }

    // Shows the tapped option as the user's own message.
    Future<void> echoUser(String text) async {
      final msg = Message(
        id: uuid.v4(),
        text: text,
        createdAt: DateTime.now(),
        parsedTransaction: null,
        isSystem: false,
        groupId: selectedGroupId.value,
        userId: AuthService.instance.userId,
      );
      await DBService.instance.insertMessage(msg);
      if (selectedGroupId.value != null) {
        AutoSyncService.instance.syncMessage(msg);
      }
      messagesState.value = [msg, ...messagesState.value];
      listKey.value.currentState?.insertItem(
        0,
        duration: const Duration(milliseconds: 300),
      );
    }

    Future<void> runQuick(String label, Future<void> Function() action) async {
      clearReplies();
      await echoUser(label);
      await action();
    }

    QuickReply quick(
      String label,
      Future<void> Function() action, {
      IconData? icon,
      CoinVloIconKind? customIcon,
      bool primary = false,
      bool destructive = false,
    }) {
      return QuickReply(
        label,
        icon: icon,
        customIcon: customIcon,
        primary: primary,
        destructive: destructive,
        onTap: () => runQuick(label, action),
      );
    }

    Future<String> monthLine(DateTime ts) async {
      final totals = await DBService.instance.getTotalsBetween(
        DateTime(ts.year, ts.month, 1),
        DateTime(
          ts.year,
          ts.month + 1,
          1,
        ).subtract(const Duration(milliseconds: 1)),
        groupId: selectedGroupId.value,
      );
      final income = (totals['income'] as num).toDouble();
      final expense = (totals['expense'] as num).toDouble();
      final balance = (totals['balance'] as num).toDouble();
      final parts = <String>[
        if (income > 0) '${tr('masuk', 'in')} ${formatRupiah(income)}',
        if (expense > 0 || income == 0)
          '${tr('keluar', 'out')} ${formatRupiah(expense)}',
        '${tr('saldo', 'balance')} ${formatRupiah(balance)}',
      ];
      return '${tr('Bulan ini', 'This month')} · ${parts.join(' · ')}';
    }

    Future<void> sendHelp() async {
      final help = tr(
        '❓ Aku belum mengerti pesan itu.\n\n'
            '📝 Coba tulis seperti:\n'
            '  • "makan siang 35rb pakai GoPay"\n'
            '  • "ngopi 20k semalam" (10k, 1jt500, setengah juta juga bisa)\n'
            '  • "talangin Budi makan 150rb" / "Budi udah bayar"\n'
            '  • "saldo BCA sekarang 3.2jt"\n'
            '  • "anggaran makan 1jt" (atur batas bulanan)\n'
            '  • "tarik tunai 500rb dari BRI" / "transfer 200rb dari BRI ke Jago"\n\n'
            '🗓 Banyak sekaligus, lengkap dengan tanggal dan akun:\n'
            '  "Tanggal 11 Desember jajan 10rb, beli baju 150rb. Semua dari BRI."\n'
            '  Boleh beberapa paragraf, tiap paragraf punya tanggal sendiri.\n\n'
            '✏️ Salah catat? Ketik "eh salah, harusnya 30rb" atau "pakai BCA".\n\n'
            '📊 Atau tanya / laporan:\n'
            '  • "aman jajan berapa hari ini?"\n'
            '  • "ringkasan bulan ini" / "cek piutang"\n'
            '  • "buat laporan pdf bulan ini"',
        '❓ I didn\'t understand that message.\n\n'
            '📝 Try writing like:\n'
            '  • "lunch 15 from BCA"\n'
            '  • "coffee 5k last night" (1.5k, half a million also work)\n'
            '  • "spotted Alex 50k" / "Alex paid back"\n'
            '  • "balance BCA now 500k"\n'
            '  • "budget food 1000" (set a monthly limit)\n'
            '  • "withdraw 100 from BCA" / "transfer 50 from BCA to Cash"\n\n'
            '🗓 Many at once, with a date and an account:\n'
            '  "December 11: snacks 10, shirt 150. All from BCA."\n'
            '  Several paragraphs are fine, each with its own date.\n\n'
            '✏️ Wrong entry? Type "oops, make it 30" or "use BCA".\n\n'
            '📊 Or ask / export:\n'
            '  • "safe to spend today?"\n'
            '  • "summary this month" / "check ious"\n'
            '  • "export pdf this month"',
      );
      await sendSystemReply(help, groupId: selectedGroupId.value);
    }

    // ---- After saving: undo / change category ----
    Future<void> undoSaved(List<String> ids) async {
      await DBService.instance.deleteTransactionsSoft(ids);
      for (final id in ids) {
        await refreshTx(id);
      }
      await sendSystemReply(
        tr(
          '↩️ Dibatalkan. Transaksi dihapus.',
          '↩️ Undone. Transaction removed.',
        ),
        groupId: selectedGroupId.value,
      );
    }

    Future<void> changeCategoryTo(
      TransactionModel tx,
      String text,
      String name,
    ) async {
      await DBService.instance.updateTransactionCategory(tx.id, name);
      await refreshTx(tx.id);
      await learn(text, name);
      await sendSystemReply(
        tr(
          '✓ Kategori diubah ke $name. Lain kali aku ingat.',
          '✓ Category changed to $name. I\'ll remember next time.',
        ),
        groupId: selectedGroupId.value,
      );
    }

    Future<List<String>> categoryChoices({
      required bool isIncome,
      required String text,
    }) async {
      final type = isIncome ? 'income' : 'expense';
      final inGroup = selectedGroupId.value != null;
      final cats = await DBService.instance.getCategories(
        groupId: selectedGroupId.value,
        includePersonal: !inGroup,
        includeGroup: inGroup,
      );
      final names = [
        for (final c in cats)
          if (c.type == type) c.name,
      ];
      final usage = <String, int>{};
      final recent = await DBService.instance.getRecentTransactions(
        200,
        groupId: selectedGroupId.value,
      );
      for (final t in recent) {
        final c = t.category;
        if (c != null && c.isNotEmpty) usage[c] = (usage[c] ?? 0) + 1;
      }
      final ranked = rankCategories(
        names,
        usage,
        suggested: suggestCategory(await loadLearned(), text),
      );
      return ranked.isEmpty ? <String>['Lainnya'] : ranked;
    }

    Future<String> resolveCategoryName(String input, bool isIncome) async {
      final typed = input.trim();
      final low = typed.toLowerCase();
      final inGroup = selectedGroupId.value != null;
      final cats = await DBService.instance.getCategories(
        groupId: selectedGroupId.value,
        includePersonal: !inGroup,
        includeGroup: inGroup,
      );
      final type = isIncome ? 'income' : 'expense';
      for (final c in cats) {
        if (c.type == type && c.name.toLowerCase() == low) return c.name;
      }
      for (final c in cats) {
        if (c.type == type && c.name.toLowerCase().startsWith(low)) {
          return c.name;
        }
      }
      return typed.isEmpty
          ? typed
          : typed[0].toUpperCase() + typed.substring(1);
    }

    Future<void> askChangeCategory(TransactionModel tx, String text) async {
      final names = await categoryChoices(isIncome: tx.isIncome, text: text);
      await sendSystemReply(
        tr('Pindahkan ke kategori apa?', 'Which category should I move it to?'),
        groupId: selectedGroupId.value,
      );
      setReplies([
        for (final n in names) quick(n, () => changeCategoryTo(tx, text, n)),
        quick(tr('Tidak jadi', 'Cancel'), () async {
          await sendSystemReply(
            tr('Oke, tidak diubah.', 'Okay, unchanged.'),
            groupId: selectedGroupId.value,
          );
        }),
      ]);
    }

    late Future<void> Function(TransactionModel tx) askNewAmountRef;

    // Entry saved without an account: one tap moves it to the one used.
    Future<void> moveToAccount(TransactionModel tx, Account acc) async {
      final fresh = await DBService.instance.getTransactionById(tx.id) ?? tx;
      final updated = fresh.copyWith(accountId: acc.id);
      await DBService.instance.updateTransactionEdited(fresh, updated);
      unawaited(ChatMemoryStore.instance.learnFrom(updated));
      await refreshTx(tx.id);
      await sendSystemReply(
        tr('✓ Dicatat di ${acc.name}.', '✓ Saved to ${acc.name}.'),
        groupId: selectedGroupId.value,
      );
    }

    Future<List<QuickReply>> afterSaveReplies(
      List<TransactionModel> txs,
      ParsedTransaction p,
    ) async {
      if (txs.isNotEmpty) {
        lastSavedTxs.value = txs;
      }
      var accountChoices = <Account>[];
      if (txs.length == 1 && needsAccountChoice(txs.first)) {
        try {
          accountChoices = await suggestAccounts(
            groupId: selectedGroupId.value,
          );
        } catch (_) {}
      }
      final ids = txs.map((t) => t.id).toList();
      final canRecategorize =
          txs.length == 1 && (p.type == 'expense' || p.type == 'income');
      return [
        quick(
          tr('Urungkan', 'Undo'),
          () => undoSaved(ids),
          customIcon: CoinVloIconKind.undo,
        ),
        for (final acc in accountChoices)
          quick(
            acc.name,
            () => moveToAccount(txs.first, acc),
            customIcon: CoinVloIconKind.wallet,
          ),
        if (canRecategorize)
          quick(
            tr('Ganti kategori', 'Change category'),
            () => askChangeCategory(txs.first, p.description ?? ''),
            customIcon: CoinVloIconKind.category,
          ),
        if (txs.length == 1)
          quick(
            tr('Ubah nominal', 'Edit amount'),
            () => askNewAmountRef(txs.first),
            customIcon: CoinVloIconKind.manualEdit,
          ),
      ];
    }

    // ---- Single transaction ----
    Future<void> saveSingle(
      ParsedTransaction parsed,
      String id,
      DateTime timestamp,
    ) async {
      parsed = convertForeign(parsed);
      final txs = await saveParsed(parsed, id, timestamp);
      final main = txs.first;

      try {
        final idx = messagesState.value.indexWhere((m) => m.id == id);
        if (idx != -1) {
          final old = messagesState.value[idx];
          final newList = [...messagesState.value];
          newList[idx] = Message(
            id: old.id,
            text: old.text,
            createdAt: old.createdAt,
            parsedTransaction: main,
            isSystem: old.isSystem,
            groupId: old.groupId,
          );
          messagesState.value = newList;
        }
      } catch (_) {}

      await sendSystemReply(
        '${savedLine(parsed)}\n${await monthLine(timestamp)}',
        tx: txs.length == 1 ? main : null,
        groupId: selectedGroupId.value,
      );
      setReplies(await afterSaveReplies(txs, parsed));
    }

    // ---- Missing category: ask ----
    Future<void> cancelCategory() async {
      pendingCategory.value = null;
      await sendSystemReply(
        tr('Oke, tidak disimpan.', 'Okay, not saved.'),
        groupId: selectedGroupId.value,
      );
    }

    // ---- A shared bill: the whole bill, or only my part ----
    Future<void> askShare(ParsedTransaction p, String id, DateTime ts) async {
      final n = p.splitCount ?? 1;
      final part = (p.amount / n).roundToDouble();
      await sendSystemReply(
        tr(
          'Tagihan ${formatRupiah(p.amount)} dibagi $n orang = ${formatRupiah(part)} per orang.\nYang dicatat sebagai pengeluaranmu?',
          'The bill is ${formatRupiah(p.amount)} for $n people = ${formatRupiah(part)} each.\nWhich do I record as your expense?',
        ),
        groupId: selectedGroupId.value,
      );
      setReplies([
        quick(
          tr(
            'Bagianku ${SmartSuggestionsService.compactAmountLabel(part)}',
            'My part ${SmartSuggestionsService.compactAmountLabel(part)}',
          ),
          () => saveSingle(p.copyWith(amount: part), id, ts),
          primary: true,
        ),
        quick(
          tr(
            'Total ${SmartSuggestionsService.compactAmountLabel(p.amount)}',
            'Whole bill ${SmartSuggestionsService.compactAmountLabel(p.amount)}',
          ),
          () => saveSingle(p, id, ts),
        ),
        quick(tr('Batal', 'Cancel'), () async {
          clearReplies();
          await sendSystemReply(
            tr('Oke, tidak disimpan.', 'Okay, not saved.'),
            groupId: selectedGroupId.value,
          );
        }, destructive: true),
      ]);
    }

    // ---- Somebody else paid: record it anyway? ----
    Future<void> askPaidByOther(
      ParsedTransaction p,
      String id,
      DateTime ts,
    ) async {
      await sendSystemReply(
        tr(
          'Ini dibayarin orang lain, jadi tidak keluar dari uangmu. Tetap dicatat sebagai pengeluaran ${formatRupiah(p.amount)}?',
          'Someone else paid, so it did not come out of your money. Record it as a ${formatRupiah(p.amount)} expense anyway?',
        ),
        groupId: selectedGroupId.value,
      );
      setReplies([
        quick(tr('Jangan dicatat', 'Don\'t record'), () async {
          clearReplies();
          await sendSystemReply(
            tr('Oke, tidak disimpan.', 'Okay, not saved.'),
            groupId: selectedGroupId.value,
          );
        }, primary: true),
        quick(
          tr('Tetap catat', 'Record anyway'),
          () => (p.splitCount ?? 1) > 1
              ? askShare(p, id, ts)
              : saveSingle(p, id, ts),
        ),
      ]);
    }

    // ---- A cash withdrawal without a source: which account? ----
    Future<void> askWithdrawSource(
      Map<String, dynamic> intent,
      String id,
    ) async {
      final all = await DBService.instance.getAccounts();
      final gid = selectedGroupId.value;
      final cash = (intent['toAccount'] as String? ?? '').toLowerCase();
      final names = [
        for (final a in all)
          if ((gid != null
                  ? (a.scope == 'group' && a.groupId == gid)
                  : (a.scope == 'personal' || a.groupId == null)) &&
              !a.id.startsWith('saving_') &&
              a.name.toLowerCase() != cash)
            a.name,
      ];
      if (names.isEmpty) {
        await sendSystemReply(
          tr(
            'Tarik tunai dari akun mana? Kamu belum punya akun selain Kas.',
            'Withdraw from which account? You have no account besides Cash yet.',
          ),
          groupId: gid,
        );
        return;
      }
      await sendSystemReply(
        tr(
          'Tarik tunai ${formatRupiah((intent['amount'] as num).toDouble())} dari akun mana?',
          'Withdraw ${formatRupiah((intent['amount'] as num).toDouble())} from which account?',
        ),
        groupId: gid,
      );
      setReplies([
        for (final n in names.take(6))
          quick(n, () async {
            clearReplies();
            final res = await ChatCommandService.executeCommand(
              {...intent, 'fromAccount': n, 'needsSource': false},
              groupId: gid,
              messageId: id,
            );
            if (res.transactions.isNotEmpty) {
              lastSavedTxs.value = res.transactions;
            }
            await sendSystemReply(res.replyText, groupId: gid);
          }),
        quick(tr('Batal', 'Cancel'), () async {
          clearReplies();
          await sendSystemReply(
            tr('Oke, tidak disimpan.', 'Okay, not saved.'),
            groupId: gid,
          );
        }, destructive: true),
      ]);
    }

    Future<void> pickCategory(String name) async {
      final pc = pendingCategory.value;
      if (pc == null) return;
      pendingCategory.value = null;
      final p = (pc['parsed'] as ParsedTransaction).copyWith(category: name);
      await learn(p.description ?? '', name);
      if (p.paidByOther) {
        await askPaidByOther(p, pc['id'] as String, pc['ts'] as DateTime);
        return;
      }
      if ((p.splitCount ?? 1) > 1) {
        await askShare(p, pc['id'] as String, pc['ts'] as DateTime);
        return;
      }
      await saveSingle(p, pc['id'] as String, pc['ts'] as DateTime);
    }

    Future<void> askCategory(
      ParsedTransaction p,
      String id,
      DateTime ts,
    ) async {
      pendingCategory.value = {'parsed': p, 'id': id, 'ts': ts};
      final names = await categoryChoices(
        isIncome: p.isIncome,
        text: p.description ?? '',
      );
      await sendSystemReply(
        tr(
          '${formatRupiah(p.amount)} ${p.isIncome ? 'dari' : 'untuk'} apa? Pilih kategori atau ketik sendiri.',
          '${formatRupiah(p.amount)} ${p.isIncome ? 'from' : 'for'} what? Pick a category or type one.',
        ),
        groupId: selectedGroupId.value,
      );
      setReplies([
        for (final n in names) quick(n, () => pickCategory(n)),
        quick(tr('Batal', 'Cancel'), cancelCategory, destructive: true),
      ]);
    }

    // ---- Missing amount: ask ----
    Future<void> notTransaction() async {
      pendingAmount.value = null;
      await sendSystemReply(
        tr(
          'Oke 👍 Kalau mau mencatat, tulis seperti "makan siang 35rb".',
          'Okay 👍 To record one, write like "lunch 15".',
        ),
        groupId: selectedGroupId.value,
      );
    }

    Future<void> fillAmount(String amountText) async {
      final pa = pendingAmount.value;
      if (pa == null) return;
      pendingAmount.value = null;
      await handleTextRef(
        '${pa['text']} $amountText',
        pa['id'] as String,
        pa['ts'] as DateTime,
      );
    }

    Future<void> askAmountOrHelp(String text, String id, DateTime ts) async {
      if (!looksLikeTransactionAttempt(text)) {
        await sendHelp();
        return;
      }
      pendingAmount.value = {'text': text, 'id': id, 'ts': ts};
      await sendSystemReply(
        tr(
          'Aku belum menangkap nominalnya. Berapa jumlahnya?\nKetik angka (mis. 35rb) atau pilih:',
          'I didn\'t catch the amount. How much was it?\nType an amount (e.g. 15) or choose:',
        ),
        groupId: selectedGroupId.value,
      );
      // What this person usually pays for these words comes first.
      var habitual = <double>[];
      try {
        habitual = amountsFor(
          text,
          await DBService.instance.getRecentTransactions(
            300,
            groupId: selectedGroupId.value,
          ),
        );
      } catch (_) {}
      final habitLabels = [
        for (final a in habitual) SmartSuggestionsService.compactAmountLabel(a),
      ];
      final fixed = LocaleService.instance.isIndonesian
          ? const ['10rb', '25rb', '50rb', '100rb']
          : const ['10', '25', '50', '100'];
      setReplies([
        for (final a in habitLabels) quick(a, () => fillAmount(a)),
        for (final a
            in fixed
                .where((a) => !habitLabels.contains(a))
                .take(4 - habitLabels.length.clamp(0, 3)))
          quick(a, () => fillAmount(a)),
        quick(tr('Bukan transaksi', 'Not a transaction'), notTransaction),
      ]);
    }

    // ---- Confirm (voice / OCR) ----
    Future<void> confirmYes({bool auto = false}) async {
      final pc = pendingConfirm.value;
      if (pc == null) return;
      autoConfirmTimer.value?.cancel();
      final p = convertForeign(pc['parsed'] as ParsedTransaction);
      final messageId = (pc['messageId'] as String?) ?? uuid.v4();
      pendingConfirm.value = null;
      final now = DateTime.now();
      final txs = await saveParsed(p, messageId, now);
      await sendSystemReply(
        '${savedLine(p)}\n${auto ? tr('Disimpan otomatis · ', 'Auto-saved · ') : ''}${await monthLine(now)}',
        tx: txs.length == 1 ? txs.first : null,
        groupId: selectedGroupId.value,
      );
      setReplies(await afterSaveReplies(txs, p));
    }

    Future<void> confirmEdit() async {
      final pc = pendingConfirm.value;
      if (pc == null) return;
      autoConfirmTimer.value?.cancel();
      final p = pc['parsed'] as ParsedTransaction;
      final source = pc['source'] as String;
      final messageId = pc['messageId'] as String?;
      final edited = await showEditDialogRef(p);
      if (edited == null) {
        setReplies(confirmRepliesRef());
        return;
      }
      if (edited.category != null && edited.category != p.category) {
        await learn(p.description ?? '', edited.category!);
      }
      await promptConfirmRef(
        edited,
        source: source,
        autoSave: false,
        messageId: messageId,
      );
    }

    Future<void> confirmCancel() async {
      autoConfirmTimer.value?.cancel();
      pendingConfirm.value = null;
      await sendSystemReply(
        tr('Oke, tidak disimpan.', 'Okay, not saved.'),
        groupId: selectedGroupId.value,
      );
    }

    List<QuickReply> confirmReplies() => [
      quick(tr('Ya, simpan', 'Yes, save'), confirmYes, primary: true),
      quick(
        tr('Ubah', 'Edit'),
        confirmEdit,
        customIcon: CoinVloIconKind.manualEdit,
      ),
      quick(tr('Batal', 'Cancel'), confirmCancel, destructive: true),
    ];
    confirmRepliesRef = confirmReplies;

    // ---- Batch ----
    Future<void> batchSave() async {
      final pb = pendingBatch.value;
      if (pb == null) return;
      final batch = pb['batch'] as List<ParsedTransaction>;
      final messageId = (pb['messageId'] as String?) ?? uuid.v4();
      pendingBatch.value = null;
      batchCard.value = null;
      final now = DateTime.now();
      final ids = <String>[];
      for (final p in batch) {
        final txs = await saveParsed(p, messageId, now);
        ids.addAll(txs.map((t) => t.id));
      }
      await sendSystemReply(
        '✓ ${tr('${batch.length} transaksi tersimpan.', '${enCount(batch.length, 'transaction')} saved.')}\n${await monthLine(now)}',
        groupId: selectedGroupId.value,
      );
      setReplies([
        quick(
          tr('Urungkan semua', 'Undo all'),
          () => undoSaved(ids),
          customIcon: CoinVloIconKind.undo,
        ),
      ]);
    }

    Future<void> batchCancel() async {
      pendingBatch.value = null;
      batchCard.value = null;
      await sendSystemReply(
        tr('Oke, batch tidak disimpan.', 'Okay, batch not saved.'),
        groupId: selectedGroupId.value,
      );
    }

    List<QuickReply> batchReplies() => [
      quick(tr('Simpan semua', 'Save all'), batchSave, primary: true),
      quick(tr('Batal', 'Cancel'), batchCancel, destructive: true),
    ];

    Future<void> batchRemove(int index) async {
      final pb = pendingBatch.value;
      if (pb == null) return;
      final batch = [...(pb['batch'] as List<ParsedTransaction>)];
      if (index < 0 || index >= batch.length) return;
      batch.removeAt(index);
      if (batch.isEmpty) {
        pendingBatch.value = null;
        batchCard.value = null;
        clearReplies();
        await sendSystemReply(
          tr(
            'Semua item dihapus, tidak ada yang disimpan.',
            'All items removed, nothing saved.',
          ),
          groupId: selectedGroupId.value,
        );
        return;
      }
      pendingBatch.value = {
        'batch': batch,
        if (pb['messageId'] != null) 'messageId': pb['messageId'],
      };
      batchCard.value?.items = batch;
      refreshMessages();
      setReplies(batchReplies());
    }

    Future<void> batchEdit(int n) async {
      final pb = pendingBatch.value;
      if (pb == null) return;
      final batch = pb['batch'] as List<ParsedTransaction>;
      if (n < 1 || n > batch.length) {
        await sendSystemReply(
          tr(
            'Nomor $n tidak ada. Pilih 1-${batch.length}.',
            'Item #$n does not exist. Pick 1-${batch.length}.',
          ),
          groupId: selectedGroupId.value,
        );
        setReplies(batchReplies());
        return;
      }
      final edited = await showEditDialogRef(batch[n - 1]);
      if (edited != null) {
        final newBatch = [...batch];
        newBatch[n - 1] = edited;
        pendingBatch.value = {
          'batch': newBatch,
          if (pb['messageId'] != null) 'messageId': pb['messageId'],
        };
        if (batchCard.value != null) {
          batchCard.value!.items = newBatch;
          refreshMessages();
        } else {
          await sendSystemReply(
            batchSummaryRef(newBatch),
            groupId: selectedGroupId.value,
          );
        }
      }
      setReplies(batchReplies());
    }

    batchEditRef = batchEdit;

    // ---- Delete ----
    Future<void> deleteYes() async {
      final pd = pendingDelete.value;
      if (pd == null) return;
      final ids = (pd['ids'] as List<String>?) ?? <String>[];
      pendingDelete.value = null;
      if (ids.isEmpty) {
        await sendSystemReply(
          tr(
            'Tidak ada transaksi untuk dihapus.',
            'No transactions to delete.',
          ),
          groupId: selectedGroupId.value,
        );
        return;
      }
      await DBService.instance.deleteTransactionsSoft(ids);
      for (final id in ids) {
        await refreshTx(id);
      }
      await sendSystemReply(
        '✓ ${tr('${ids.length} transaksi dihapus.', '${enCount(ids.length, 'transaction')} deleted.')}\n${await monthLine(DateTime.now())}',
        groupId: selectedGroupId.value,
      );
    }

    Future<void> deleteCancel() async {
      pendingDelete.value = null;
      await sendSystemReply(
        tr('Oke, tidak ada yang dihapus.', 'Okay, nothing deleted.'),
        groupId: selectedGroupId.value,
      );
    }

    List<QuickReply> deleteReplies() => [
      quick(tr('Ya, hapus', 'Yes, delete'), deleteYes, destructive: true),
      quick(tr('Batal', 'Cancel'), deleteCancel),
    ];

    // ---- Edit a saved transaction from a list card ----
    Future<void> applyNewAmount(String id, double amount) async {
      pendingEditAmount.value = null;
      await DBService.instance.updateTransactionAmount(id, amount);
      await refreshTx(id);
      await sendSystemReply(
        tr(
          '✓ Nominal diubah menjadi ${formatRupiah(amount)}.',
          '✓ Amount updated to ${formatRupiah(amount)}.',
        ),
        groupId: selectedGroupId.value,
      );
    }

    Future<void> askNewAmount(TransactionModel tx) async {
      pendingEditAmount.value = {'id': tx.id};
      await sendSystemReply(
        tr(
          'Nominal baru untuk ${transactionTitle(tx)}? Ketik angka (mis. 40rb).',
          'New amount for ${transactionTitle(tx)}? Type a number (e.g. 40).',
        ),
        groupId: selectedGroupId.value,
      );
      setReplies([
        quick(tr('Batal', 'Cancel'), () async {
          pendingEditAmount.value = null;
          await sendSystemReply(
            tr('Oke, tidak diubah.', 'Okay, unchanged.'),
            groupId: selectedGroupId.value,
          );
        }, destructive: true),
      ]);
    }

    askNewAmountRef = askNewAmount;

    Future<void> confirmDeleteOne(TransactionModel tx) async {
      pendingDelete.value = {
        'ids': <String>[tx.id],
        'txs': [tx],
      };
      await sendSystemReply(
        tr('Hapus transaksi ini?', 'Delete this transaction?'),
        card: DeleteCardData(txs: [tx]),
        groupId: selectedGroupId.value,
      );
      setReplies(deleteReplies());
    }

    Future<void> openTxActions(TransactionModel tx) async {
      final canRecategorize =
          tx.type == null || tx.type == 'expense' || tx.type == 'income';
      await sendSystemReply(
        '${transactionTitle(tx)} · ${formatRupiah(tx.amount)}. ${tr('Mau diapakan?', 'What would you like to do?')}',
        groupId: selectedGroupId.value,
      );
      setReplies([
        if (canRecategorize)
          quick(
            tr('Ganti kategori', 'Change category'),
            () => askChangeCategory(tx, tx.description ?? ''),
            customIcon: CoinVloIconKind.category,
          ),
        quick(
          tr('Ubah nominal', 'Edit amount'),
          () => askNewAmount(tx),
          customIcon: CoinVloIconKind.manualEdit,
        ),
        quick(
          tr('Hapus', 'Delete'),
          () => confirmDeleteOne(tx),
          customIcon: CoinVloIconKind.trash,
          destructive: true,
        ),
        QuickReply(tr('Tutup', 'Close'), onTap: clearReplies),
      ]);
    }

    // ---- Typed answers to a pending question ----
    // Returns true when [text] answered a pending question. Anything else is
    // a new message: the unfinished one is dropped (and the user is told).
    Future<bool> handlePendingReply(String text) async {
      Future<void> dropped(String what) => sendSystemReply(
        tr('$what tidak disimpan.', '$what was discarded.'),
        groupId: selectedGroupId.value,
      );

      if (pendingConfirm.value != null) {
        switch (classifyReply(text)) {
          case ReplyKind.yes:
            await confirmYes();
            return true;
          case ReplyKind.edit:
            await confirmEdit();
            return true;
          case ReplyKind.cancel:
            await confirmCancel();
            return true;
          case ReplyKind.other:
            autoConfirmTimer.value?.cancel();
            pendingConfirm.value = null;
            await dropped(tr('Transaksi sebelumnya', 'Previous transaction'));
        }
      }

      if (pendingBatch.value != null) {
        final editMatch = RegExp(
          r'^\s*edit\s+(\d+)\s*$',
          caseSensitive: false,
        ).firstMatch(text);
        if (editMatch != null) {
          await batchEdit(int.parse(editMatch.group(1)!));
          return true;
        }
        switch (classifyReply(text)) {
          case ReplyKind.yes:
            await batchSave();
            return true;
          case ReplyKind.cancel:
            await batchCancel();
            return true;
          case ReplyKind.edit:
            await sendSystemReply(
              tr(
                'Pakai tombol "Ubah #N", atau ketik "edit 1" untuk item pertama.',
                'Use the "Edit #N" button, or type "edit 1" for the first item.',
              ),
              groupId: selectedGroupId.value,
            );
            setReplies(batchReplies());
            return true;
          case ReplyKind.other:
            pendingBatch.value = null;
            batchCard.value = null;
            await dropped(tr('Batch sebelumnya', 'Previous batch'));
        }
      }

      if (pendingDelete.value != null) {
        // "hapus"/"delete" alone confirms; longer commands start a new action.
        final lowered = text.trim().toLowerCase();
        final exactDelete = lowered == 'hapus' || lowered == 'delete';
        final kind = exactDelete
            ? ReplyKind.yes
            : classifyReply(text, extraYes: const {'konfirmasi', 'confirm'});
        switch (kind) {
          case ReplyKind.yes:
            await deleteYes();
            return true;
          case ReplyKind.cancel:
            await deleteCancel();
            return true;
          case ReplyKind.edit:
          case ReplyKind.other:
            pendingDelete.value = null;
            await sendSystemReply(
              tr(
                'Penghapusan sebelumnya dibatalkan.',
                'Previous deletion cancelled.',
              ),
              groupId: selectedGroupId.value,
            );
        }
      }

      if (pendingCategory.value != null) {
        if (classifyReply(text) == ReplyKind.cancel) {
          await cancelCategory();
          return true;
        }
        final trimmed = text.trim();
        if (trimmed.isNotEmpty &&
            trimmed.length <= 40 &&
            parseAmount(trimmed) == null) {
          final isIncome =
              (pendingCategory.value!['parsed'] as ParsedTransaction).isIncome;
          await pickCategory(await resolveCategoryName(trimmed, isIncome));
          return true;
        }
        pendingCategory.value = null;
        await dropped(tr('Transaksi sebelumnya', 'Previous transaction'));
      }

      if (pendingEditAmount.value != null) {
        if (classifyReply(text) == ReplyKind.cancel) {
          pendingEditAmount.value = null;
          await sendSystemReply(
            tr('Oke, tidak diubah.', 'Okay, unchanged.'),
            groupId: selectedGroupId.value,
          );
          return true;
        }
        final amount = parseAmount(text);
        if (amount != null && amount > 0) {
          await applyNewAmount(
            pendingEditAmount.value!['id'] as String,
            amount,
          );
          return true;
        }
        pendingEditAmount.value = null;
      }

      if (pendingAmount.value != null) {
        if (classifyReply(text) == ReplyKind.cancel) {
          await notTransaction();
          return true;
        }
        if (parseAmount(text) != null) {
          await fillAmount(text);
          return true;
        }
        pendingAmount.value = null;
      }
      return false;
    }

    // Helper: prompt confirmation for voice/OCR
    Future<void> promptConfirm(
      ParsedTransaction parsedPart, {
      required String source,
      bool autoSave = false,
      String? messageId,
    }) async {
      if (!context.mounted) return;

      final label = typeLabelOf(parsedPart);
      final dateLabel = parsedPart.date != null
          ? formatLocalizedDate(parsedPart.date!, 'dd MMM yyyy')
          : tr('hari ini', 'today');
      final catLabel = parsedPart.category ?? '-';

      final accountLabel =
          parsedPart.accountName ??
          (parsedPart.accountId != null
              ? tr('akun dipilih', 'selected account')
              : null);

      pendingConfirm.value = {
        'parsed': parsedPart,
        'source': source,
        if (messageId != null) 'messageId': messageId,
      };
      autoConfirmTimer.value?.cancel();

      await sendSystemReply(
        '${tr('Saya tangkap', 'I got')}:\n'
        '$label ${formatCurrency(parsedPart.amount, currencyCode: parsedPart.currency)} · $catLabel · $dateLabel'
        '${accountLabel == null ? '' : ' · $accountLabel'}\n'
        '${tr('Simpan?', 'Save?')}'
        '${autoSave ? tr(' (disimpan otomatis dalam 5 detik)', ' (auto-saving in 5 seconds)') : ''}',
        groupId: selectedGroupId.value,
      );
      setReplies(confirmReplies());

      if (autoSave) {
        autoConfirmTimer.value = Timer(const Duration(seconds: 5), () async {
          // Only if this same prompt is still waiting: then it is saved the
          // same way as a tap on "Ya, simpan" (card, month line, undo).
          if (pendingConfirm.value != null &&
              pendingConfirm.value!['source'] == source) {
            await confirmYes(auto: true);
          }
        });
      }
    }

    promptConfirmRef = promptConfirm;

    batchSummaryRef = batchSummary;

    // Helper: show edit dialog
    showEditDialogRef = (p) => showEditParsedTransactionDialog(context, p);

    // Send message logic
    Future<void> sendMessage(String text) async {
      if (text.isEmpty) return;

      final id = uuid.v4();
      final timestamp = DateTime.now();

      final userMsg = Message(
        id: id,
        text: text,
        createdAt: timestamp,
        parsedTransaction: null,
        isSystem: false,
        groupId: selectedGroupId.value,
        userId: AuthService.instance.userId,
      );

      await DBService.instance.insertMessage(userMsg);

      // Auto-sync to cloud (non-blocking)
      if (selectedGroupId.value != null) {
        AutoSyncService.instance.syncMessage(userMsg);
        unawaited(notifyGroupMembers(selectedGroupId.value!, text));
      }

      messagesState.value = [userMsg, ...messagesState.value];
      listKey.value.currentState?.insertItem(
        0,
        duration: const Duration(milliseconds: 300),
      );

      clearReplies();
      if (await handlePendingReply(text)) {
        unawaited(refreshSmartHints());
        return;
      }
      await handleTextRef(text, id, timestamp);
      unawaited(refreshSmartHints());
    }

    TransactionModel? txForMessage(Message m) {
      if (m.parsedTransaction != null) return m.parsedTransaction;
      final c = richCards.value[m.id] ?? storedCard(m);
      if (c is SavedCardData) return c.tx;
      return null;
    }

    void quoteReplyMessage(Message m) {
      final card = richCards.value[m.id] ?? storedCard(m);
      final tx = txForMessage(m);
      final title = tx != null
          ? '${transactionTitle(tx)} · ${formatCurrency(tx.amount, currencyCode: tx.currency)}'
          : (m.isSystem
                ? 'CoinVlo'
                : (m.senderName ?? tr('Pesan Anda', 'Your message')));
      // The category in the app language, and not again when the title
      // already is the category.
      final catLabel = tx?.category == null
          ? null
          : CategoryCatalog.displayName(tx!.category);
      final subtitle = tx != null
          ? [
              if (catLabel != null && catLabel != transactionTitle(tx))
                catLabel,
              formatLocalizedDate(tx.date, 'd MMM'),
            ].join(' · ')
          : m.text.trim().replaceAll('\n', ' ');
      replyTarget.value = {
        'message': m,
        'tx': tx,
        'title': title,
        'subtitle': subtitle.length > 72
            ? '${subtitle.substring(0, 72)}…'
            : subtitle,
      };
      if (card is SavedCardData) {
        unawaited(() async {
          final fresh = await DBService.instance.getTransactionById(card.tx.id);
          if (fresh != null && replyTarget.value?['message'] == m) {
            replyTarget.value = {...replyTarget.value!, 'tx': fresh};
          }
        }());
      }
    }

    Future<TransactionModel?> resolveLastTx() async {
      final quotedTx = replyTarget.value?['tx'] as TransactionModel?;
      if (quotedTx != null) {
        final fresh = await DBService.instance.getTransactionById(quotedTx.id);
        if (fresh != null) return fresh;
      }
      if (lastSavedTxs.value.isNotEmpty) {
        final fresh = await DBService.instance.getTransactionById(
          lastSavedTxs.value.first.id,
        );
        if (fresh != null) return fresh;
      }
      final recent = await DBService.instance.getRecentTransactions(
        1,
        groupId: selectedGroupId.value,
      );
      return recent.isEmpty ? null : recent.first;
    }

    Future<bool> handleFollowUpEdit(
      String text,
      String id,
      DateTime timestamp,
    ) async {
      final quotedTx = replyTarget.value?['tx'] as TransactionModel?;
      final low = text.trim().toLowerCase();
      if (quotedTx != null && (low == 'hapus' || low == 'delete')) {
        replyTarget.value = null;
        await confirmDeleteOne(quotedTx);
        return true;
      }

      // Chained addition right after a saved entry ("tambah parkir 5rb",
      // "nambah es teh 8rb"): inherits previous tx's account & date when omitted.
      var chained = parseChainedAddFollowUp(text);
      if (chained != null) {
        // "tambah cicilan hp 600rb x 6" or "tambah hutang budi 50rb" are
        // commands, not one more line on the last entry: only chain what
        // would have been an ordinary entry anyway.
        final whole = await ParserService.instance.parseIntent(
          text,
          groupId: selectedGroupId.value,
        );
        if (whole['intent'] != 'create') chained = null;
      }
      if (chained != null) {
        final prev = await resolveLastTx();
        if (prev != null) {
          final parsed = await ParserService.instance.parseText(
            chained.rawEntry,
            groupId: selectedGroupId.value,
            useDefaultAccount: prev.accountId == null,
          );
          if (parsed != null) {
            var enriched = await applyLearned(parsed, chained.rawEntry);
            if (enriched.accountId == null && prev.accountId != null) {
              final prevAcc = await DBService.instance.getAccount(
                prev.accountId!,
              );
              enriched = enriched.copyWith(
                accountId: prev.accountId,
                accountName: prevAcc?.name,
              );
            }
            if (parsed.date == null) {
              enriched = enriched.copyWith(date: prev.date);
            }
            replyTarget.value = null;
            await saveSingle(convertForeign(enriched), id, timestamp);
            return true;
          }
        }
      }

      final edits = parseCompoundFollowUpEdits(text);
      if (edits.isEmpty) return false;
      final initialTx = await resolveLastTx();
      replyTarget.value = null;
      if (initialTx == null) {
        await sendSystemReply(
          tr(
            'Belum ada transaksi terbaru untuk diubah.',
            'No recent transaction found to update.',
          ),
          groupId: selectedGroupId.value,
        );
        return true;
      }

      var appliedAny = false;
      for (final edit in edits) {
        final tx =
            await DBService.instance.getTransactionById(initialTx.id) ??
            initialTx;
        switch (edit.kind) {
          case FollowUpEditKind.amount:
            final amount =
                parseAmount(edit.value) ?? parseFlexibleAmount(edit.value);
            if (amount == null || amount <= 0) continue;
            await applyNewAmount(tx.id, amount);
            appliedAny = true;
          case FollowUpEditKind.category:
            final resolved = await resolveCategoryName(edit.value, tx.isIncome);
            await changeCategoryTo(tx, tx.description ?? '', resolved);
            appliedAny = true;
          case FollowUpEditKind.account:
            final accounts = await DBService.instance.getAccounts();
            final scoped = accounts.where((a) {
              if (selectedGroupId.value != null) {
                return a.scope == 'group' && a.groupId == selectedGroupId.value;
              }
              return a.scope == 'personal' || a.groupId == null;
            }).toList();
            final needle = edit.value.toLowerCase();
            final matched = scoped
                .where((a) => a.name.toLowerCase().contains(needle))
                .firstOrNull;
            if (matched == null) {
              await sendSystemReply(
                tr(
                  'Akun "${edit.value}" tidak ditemukan.',
                  'Account "${edit.value}" was not found.',
                ),
                groupId: selectedGroupId.value,
              );
              return true;
            }
            await DBService.instance.updateTransactionEdited(
              tx,
              tx.copyWith(accountId: matched.id),
            );
            await refreshTx(tx.id);
            await sendSystemReply(
              tr(
                '✓ Akun diubah ke ${matched.name}.',
                '✓ Account updated to ${matched.name}.',
              ),
              groupId: selectedGroupId.value,
            );
            appliedAny = true;
          case FollowUpEditKind.date:
            final dt = parseFollowUpDateToken(edit.value);
            if (dt == null) continue;
            await DBService.instance.updateTransactionEdited(
              tx,
              tx.copyWith(date: dt),
            );
            await refreshTx(tx.id);
            await sendSystemReply(
              tr(
                '✓ Tanggal diubah ke ${formatLocalizedDate(dt, 'd MMM yyyy')}.',
                '✓ Date updated to ${formatLocalizedDate(dt, 'd MMM yyyy')}.',
              ),
              groupId: selectedGroupId.value,
            );
            appliedAny = true;
          case FollowUpEditKind.duplicate:
            final now = DateTime.now();
            final copy = TransactionModel(
              id: uuid.v4(),
              amount: tx.amount,
              currency: tx.currency,
              category: tx.category,
              description: tx.description,
              date: now,
              createdAt: now,
              isIncome: tx.isIncome,
              type: tx.type,
              scope: tx.scope,
              groupId: selectedGroupId.value,
              accountId: tx.accountId,
              goalId: tx.goalId,
            );
            await TransactionRecorder.record(copy);
            lastSavedTxs.value = [copy];
            await sendSystemReply(
              '${tr('✓ Dicatat lagi', '✓ Duplicated')}: ${transactionTitle(copy)} ${formatCurrency(copy.amount, currencyCode: copy.currency)}\n${await monthLine(now)}',
              tx: copy,
              groupId: selectedGroupId.value,
            );
            return true;
        }
      }
      return appliedAny;
    }

    // Parse and act on a message (not an answer to a pending question).
    Future<void> handleText(String text, String id, DateTime timestamp) async {
      // Natural follow-up edit or chained add ("ubah jadi 35rb", "tambah parkir 5rb", etc.)
      if (await handleFollowUpEdit(text, id, timestamp)) return;

      // Parse as normal message using parseIntent to handle batch transactions and commands
      final intent = await ParserService.instance.parseIntent(
        text,
        groupId: selectedGroupId.value,
      );

      if (intent != null && intent['needsSource'] == true) {
        await askWithdrawSource(intent, id);
        return;
      }

      // Phase 2 module commands: paired transfer, gold, recurring, goal deposit, split bill
      final cmdRes = await ChatCommandService.executeCommand(
        intent,
        groupId: selectedGroupId.value,
        messageId: id,
      );
      if (cmdRes.handled) {
        if (cmdRes.transactions.isNotEmpty) {
          lastSavedTxs.value = cmdRes.transactions;
        }
        final primaryTx = cmdRes.transactions.length == 1
            ? cmdRes.transactions.first
            : null;
        await sendSystemReply(
          cmdRes.replyText,
          tx: primaryTx,
          groupId: selectedGroupId.value,
        );
        return;
      }

      // Handle delete intent
      if (intent != null && intent['intent'] == 'delete') {
        final deleteSpec =
            intent['delete'] ?? intent['deleteSpec'] ?? <String, dynamic>{};
        List<TransactionModel> txs = [];
        final mode = (deleteSpec['mode'] as String?) ?? 'range';

        if (mode == 'last') {
          final count = (deleteSpec['count'] as int?) ?? 1;
          txs = await DBService.instance.getRecentTransactions(
            count,
            groupId: selectedGroupId.value,
          );
        } else if (mode == 'range') {
          final start =
              (deleteSpec['start'] as DateTime?) ??
              DateTime.fromMillisecondsSinceEpoch(0);
          final end = (deleteSpec['end'] as DateTime?) ?? DateTime.now();
          txs = await DBService.instance.getTransactionsBetween(
            start,
            end,
            groupId: selectedGroupId.value,
          );
        } else if (mode == 'all') {
          txs = await DBService.instance.getTransactionsBetween(
            DateTime.fromMillisecondsSinceEpoch(0),
            DateTime.now(),
            groupId: selectedGroupId.value,
          );
        }

        if (txs.isEmpty) {
          await sendSystemReply(
            tr(
              '❌ Tidak ada transaksi yang cocok untuk dihapus.',
              '❌ No matching transactions to delete.',
            ),
            groupId: selectedGroupId.value,
          );
          return;
        }

        // Prepare confirmation message
        final ids = txs.map((t) => t.id).toList();
        pendingDelete.value = {'ids': ids, 'txs': txs};

        final sb = StringBuffer();
        sb.writeln(
          tr(
            '⚠️ Perintah penghapusan terdeteksi!',
            '⚠️ Delete command detected!',
          ),
        );
        sb.writeln(
          tr(
            '\nAnda akan menghapus ${txs.length} transaksi:',
            '\nYou are about to delete ${enCount(txs.length, 'transaction')}:',
          ),
        );
        sb.writeln('');

        var i = 1;
        for (final t in txs) {
          final typeLabel =
              t.type ??
              (t.isIncome
                  ? tr('Pendapatan', 'Income')
                  : tr('Pengeluaran', 'Expense'));
          sb.writeln(
            '  ${i++}. ${DateFormat('dd/MM/yyyy').format(t.date)} - '
            '${t.category ?? '-'} - '
            '${formatCurrency(t.amount, currencyCode: t.currency)} - '
            '$typeLabel',
          );
          if (i > 20) break; // show max 20 transactions
        }

        if (txs.length > 20) {
          sb.writeln(
            tr(
              '  ...dan ${txs.length - 20} transaksi lainnya',
              '  ...and ${txs.length - 20} more',
            ),
          );
        }

        sb.writeln('');
        sb.writeln(tr('Hapus transaksi ini?', 'Delete these transactions?'));

        await sendSystemReply(
          sb.toString(),
          card: DeleteCardData(txs: txs),
          groupId: selectedGroupId.value,
        );
        setReplies(deleteReplies());
        return;
      }

      // Handle PDF / CSV report generation commands ("buat laporan pdf bulan ini", "export pdf oktober")
      if (intent['intent'] == 'report') {
        final period = intent['period'] as Map<String, dynamic>?;
        final now = DateTime.now();
        final start =
            (period?['start'] as DateTime?) ?? DateTime(now.year, now.month, 1);
        final end =
            (period?['end'] as DateTime?) ??
            DateTime(
              now.year,
              now.month + 1,
              1,
            ).subtract(const Duration(milliseconds: 1));
        final periodLabel =
            (period?['label'] as String?)?.trim().isNotEmpty == true
            ? localizedPeriodLabel(period!['label'] as String)
            : tr('bulan ini', 'this month');
        final format = intent['format']?.toString() == 'csv' ? 'csv' : 'pdf';
        final categoryFilter = intent['category']?.toString();

        final result = await ReportExportService.instance
            .generateReportForPeriod(
              start: start,
              end: end,
              periodLabel: periodLabel,
              groupId: selectedGroupId.value,
              format: format,
              categoryFilter: categoryFilter,
            );

        final replyText = tr(
          '📄 Laporan ${format.toUpperCase()} ($periodLabel · ${result.spaceLabel}) siap! ${result.txCount} transaksi · masuk ${formatCurrency(result.income)} · keluar ${formatCurrency(result.expense)}.',
          '📄 ${format.toUpperCase()} report ($periodLabel · ${result.spaceLabel}) ready! ${enCount(result.txCount, 'transaction')} · in ${formatCurrency(result.income)} · out ${formatCurrency(result.expense)}.',
        );
        await sendSystemReply(
          replyText,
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
          groupId: selectedGroupId.value,
        );
        return;
      }

      // Handle conversational financial Q&A queries (budget, account, goal, compare, category, safe_spend, cashflow)
      if (intent['intent'] == 'query') {
        final answer = await ChatQaService.answerQuery(
          intent,
          groupId: selectedGroupId.value,
        );
        final matchedTxs = answer.transactions;
        if (matchedTxs != null && matchedTxs.isNotEmpty) {
          await sendSystemReply(
            answer.text,
            card: TxListCardData(
              title: tr('Transaksi terkait', 'Matching transactions'),
              txs: matchedTxs,
              onTap: (t) => openTxActions(t),
              onOpenHistory: () {
                Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) => TransactionHistoryScreen(
                      initialPocket: selectedGroupId.value ?? 'personal',
                    ),
                  ),
                );
              },
            ),
            groupId: selectedGroupId.value,
          );
        } else {
          await sendSystemReply(answer.text, groupId: selectedGroupId.value);
        }
        return;
      }

      // Handle summary/list query intents
      if ((intent['intent'] == 'summary' || intent['intent'] == 'list')) {
        final period = intent['period'] as Map<String, dynamic>?;
        DateTime start;
        DateTime end;
        String periodLabel = '';

        if (period != null &&
            period['start'] != null &&
            period['end'] != null) {
          start = period['start'] as DateTime;
          end = period['end'] as DateTime;
          periodLabel = localizedPeriodLabel(
            (period['label'] as String?) ?? '',
          );
        } else {
          // default to current month
          final now = DateTime.now();
          start = DateTime(now.year, now.month, 1);
          end = DateTime(
            now.year,
            now.month + 1,
            1,
          ).subtract(const Duration(milliseconds: 1));
          periodLabel = tr('bulan ini', 'this month');
        }

        if (intent['intent'] == 'summary') {
          final totals = await DBService.instance.getTotalsBetween(
            start,
            end,
            groupId: selectedGroupId.value,
          );
          final income = (totals['income'] as num).toDouble();
          final expense = (totals['expense'] as num).toDouble();
          final saving = (totals['saving'] as num).toDouble();
          final investment = (totals['investment'] as num).toDouble();
          final balance = (totals['balance'] as num).toDouble();
          final count = totals['count'] as int;

          final buffer = StringBuffer();
          buffer.writeln(
            '📊 ${tr('Ringkasan', 'Summary')} ${periodLabel.isNotEmpty ? periodLabel : tr('periode', 'period')}:',
          );
          buffer.writeln('');
          buffer.writeln(
            '  💰 ${tr('Pendapatan', 'Income')}: ${formatCurrency(income)}',
          );
          buffer.writeln(
            '  💸 ${tr('Pengeluaran', 'Expense')}: ${formatCurrency(expense)}',
          );
          buffer.writeln(
            '  🏦 ${tr('Tabungan', 'Savings')}: ${formatCurrency(saving)}',
          );
          buffer.writeln(
            '  📈 ${tr('Investasi', 'Investment')}: ${formatCurrency(investment)}',
          );
          buffer.writeln(
            '  💵 ${tr('Saldo bersih', 'Net balance')}: ${formatCurrency(balance)}',
          );
          buffer.writeln(
            '  📝 ${tr('Total transaksi', 'Total transactions')}: $count',
          );

          await sendSystemReply(
            buffer.toString(),
            card: SummaryCardData(
              periodLabel: periodLabel,
              income: income,
              expense: expense,
              saving: saving,
              investment: investment,
              balance: balance,
              count: count,
            ),
            groupId: selectedGroupId.value,
          );
          setReplies([
            quick(
              tr('Lihat transaksi', 'View transactions'),
              () => handleTextRef(
                LocaleService.instance.isIndonesian
                    ? 'daftar transaksi ${periodLabel.isNotEmpty ? periodLabel : 'bulan ini'}'
                    : 'list transactions ${periodLabel.isNotEmpty ? periodLabel : 'this month'}',
                id,
                timestamp,
              ),
              customIcon: CoinVloIconKind.history,
            ),
            quick(
              tr('Ekspor PDF', 'Export PDF'),
              () => handleTextRef(
                LocaleService.instance.isIndonesian
                    ? 'buat laporan pdf ${periodLabel.isNotEmpty ? periodLabel : 'bulan ini'}'
                    : 'export pdf ${periodLabel.isNotEmpty ? periodLabel : 'this month'}',
                id,
                timestamp,
              ),
              customIcon: CoinVloIconKind.pdf,
            ),
          ]);

          // If user asked for savings specifically, show detailed breakdown
          if (text.toLowerCase().contains('tabungan') ||
              text.toLowerCase().contains('saving')) {
            final periodKey = (period?['periodKey'] as String?) ?? 'all';
            final rows = await DBService.instance.getSavingsSummaryByPeriod(
              start: start,
              end: end,
              period: periodKey,
              groupId: selectedGroupId.value,
              limit: 100,
            );

            if (rows.isNotEmpty) {
              final sb = StringBuffer();
              sb.writeln('');
              sb.writeln(
                tr(
                  '💎 Detail Tabungan per Kategori:',
                  '💎 Savings Breakdown by Category:',
                ),
              );
              sb.writeln('');

              double totalNet = 0.0;
              double totalDeposits = 0.0;
              double totalWithdrawals = 0.0;

              for (final r in rows) {
                final cat = (r['category'] as String?) ?? '-';
                final net = (r['net'] as double?) ?? 0.0;
                final deposits = (r['deposits'] as double?) ?? 0.0;
                final withdrawals = (r['withdrawals'] as double?) ?? 0.0;
                final cnt = (r['count'] as int?) ?? 0;
                final lastAt = (r['lastAt'] as int?) ?? 0;
                final lastDt = lastAt > 0
                    ? DateFormat(
                        'dd/MM/yyyy',
                      ).format(DateTime.fromMillisecondsSinceEpoch(lastAt))
                    : '-';

                sb.writeln('  • $cat');
                sb.writeln(
                  '    ${tr('Saldo', 'Balance')}: ${formatCurrency(net)}',
                );
                sb.writeln(
                  '    ${tr('Masuk', 'Deposits')}: ${formatCurrency(deposits)} | ${tr('Keluar', 'Withdrawals')}: ${formatCurrency(withdrawals)}',
                );
                sb.writeln(
                  '    $cnt ${tr('transaksi', 'transactions')} | ${tr('Terakhir', 'Last')}: $lastDt',
                );
                sb.writeln('');

                totalNet += net;
                totalDeposits += deposits;
                totalWithdrawals += withdrawals;
              }

              sb.writeln('─────────────────');
              sb.writeln('Total: ${formatCurrency(totalNet)}');
              sb.writeln(
                '${tr('Masuk', 'Deposits')}: ${formatCurrency(totalDeposits)} | ${tr('Keluar', 'Withdrawals')}: ${formatCurrency(totalWithdrawals)}',
              );

              await sendSystemReply(
                sb.toString(),
                card: SavingsCardData(
                  rows: [
                    for (final r in rows)
                      SavingsRow(
                        category: (r['category'] as String?) ?? '-',
                        net: (r['net'] as num?)?.toDouble() ?? 0,
                        deposits: (r['deposits'] as num?)?.toDouble() ?? 0,
                        withdrawals:
                            (r['withdrawals'] as num?)?.toDouble() ?? 0,
                        count: (r['count'] as int?) ?? 0,
                      ),
                  ],
                ),
                groupId: selectedGroupId.value,
              );
            }
          }
          return;
        }

        if (intent['intent'] == 'list') {
          List<TransactionModel> txs = [];
          final periodProvided =
              period != null &&
              period['start'] != null &&
              period['end'] != null;

          if (periodProvided) {
            txs = await DBService.instance.getTransactionsBetween(
              start,
              end,
              groupId: selectedGroupId.value,
            );
          } else {
            final count = (intent['count'] as int?) ?? 10;
            txs = await DBService.instance.getRecentTransactions(
              count,
              groupId: selectedGroupId.value,
            );
          }

          if (txs.isEmpty) {
            await sendSystemReply(
              tr(
                '📋 Tidak ada transaksi ditemukan untuk periode yang diminta.',
                '📋 No transactions found for that period.',
              ),
              groupId: selectedGroupId.value,
            );
          } else {
            final buffer = StringBuffer();
            buffer.writeln(
              '📋 ${tr('Daftar Transaksi', 'Transaction List')} ${periodLabel.isNotEmpty ? '($periodLabel)' : ''}:',
            );
            buffer.writeln('');

            for (final t in txs) {
              final dateStr = DateFormat('dd/MM').format(t.date);
              final typeLabel =
                  t.type ??
                  (t.isIncome
                      ? tr('Pendapatan', 'Income')
                      : tr('Pengeluaran', 'Expense'));
              final icon = t.isIncome ? '💰' : '💸';

              buffer.writeln('$icon $dateStr - ${t.category ?? '-'}');
              buffer.writeln(
                '   ${formatCurrency(t.amount, currencyCode: t.currency)} - $typeLabel',
              );
            }

            if (!periodProvided &&
                txs.length == ((intent['count'] as int?) ?? 10)) {
              buffer.writeln('');
              buffer.writeln(
                tr('...dan transaksi lainnya', '...and more transactions'),
              );
            }

            const maxRows = 10;
            final shownTxs = txs.take(maxRows).toList();
            await sendSystemReply(
              buffer.toString(),
              card: TxListCardData(
                title:
                    '${tr('Daftar transaksi', 'Transaction list')}${periodLabel.isNotEmpty ? ' · $periodLabel' : ''}',
                txs: shownTxs,
                hiddenCount: txs.length - shownTxs.length,
                onTap: (t) => openTxActions(t),
                onOpenHistory: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => TransactionHistoryScreen(
                        initialPocket: selectedGroupId.value ?? 'personal',
                      ),
                    ),
                  );
                },
              ),
              groupId: selectedGroupId.value,
            );
          }
          return;
        }
      }

      if (intent['intent'] == 'create') {
        final transactions =
            (intent['transactions'] as List?)?.cast<ParsedTransaction>() ?? [];

        if (transactions.isEmpty) {
          await askAmountOrHelp(text, id, timestamp);
          return;
        }

        if (transactions.length > 1) {
          final enrichedBatch = <ParsedTransaction>[
            for (final item in transactions)
              convertForeign(
                await applyLearned(item, item.description ?? text),
              ),
          ];
          // Batch transactions - ask before saving
          pendingBatch.value = {'batch': enrichedBatch, 'messageId': id};
          final card = BatchCardData(
            items: [...enrichedBatch],
            onEdit: (i) {
              if (pendingBatch.value != null) batchEditRef(i + 1);
            },
            onRemove: (i) => batchRemove(i),
          );
          batchCard.value = card;
          await sendSystemReply(
            batchSummary(enrichedBatch),
            card: card,
            groupId: selectedGroupId.value,
          );
          setReplies(batchReplies());
          return;
        }

        var parsed = convertForeign(await applyLearned(transactions[0], text));
        final missingCategory =
            (parsed.type == 'expense' || parsed.type == 'income') &&
            (parsed.category == null || parsed.category!.trim().isEmpty);
        if (missingCategory) {
          await askCategory(parsed, id, timestamp);
          return;
        }
        if (parsed.paidByOther) {
          await askPaidByOther(parsed, id, timestamp);
          return;
        }
        if ((parsed.splitCount ?? 1) > 1) {
          await askShare(parsed, id, timestamp);
          return;
        }
        await saveSingle(parsed, id, timestamp);
      } else {
        // Not a transaction or command: ask for the amount, or show help.
        await askAmountOrHelp(text, id, timestamp);
      }
    }

    handleTextRef = handleText;

    // ---- Voice input ----
    void endVoiceUi() {
      if (!isListening.value && voiceLevel.value == 0) return;
      isListening.value = false;
      voiceLevel.value = 0;
      voiceText.value = '';
    }

    Future<void> handleVoiceResult(String result) async {
      if (result.isEmpty || !context.mounted) return;

      // Show what was heard as your own message, like a typed one, so the
      // group sees it too.
      final heard = Message(
        id: uuid.v4(),
        text: result,
        createdAt: DateTime.now(),
        parsedTransaction: null,
        isSystem: false,
        groupId: selectedGroupId.value,
        userId: AuthService.instance.userId,
      );
      await DBService.instance.insertMessage(heard);
      if (selectedGroupId.value != null) {
        AutoSyncService.instance.syncMessage(heard);
        unawaited(notifyGroupMembers(selectedGroupId.value!, result));
      }
      messagesState.value = [heard, ...messagesState.value];
      listKey.value.currentState?.insertItem(
        0,
        duration: const Duration(milliseconds: 300),
      );

      final intent = await ParserService.instance.parseIntent(result);
      final createList = intent != null && intent['intent'] == 'create'
          ? ((intent['transactions'] as List?)?.cast<ParsedTransaction>() ??
                <ParsedTransaction>[])
          : <ParsedTransaction>[];
      if (intent != null &&
          intent['intent'] == 'create' &&
          createList.length == 1) {
        var parsed = await applyLearned(createList.first, result);
        final missingCategory =
            (parsed.type == 'expense' || parsed.type == 'income') &&
            (parsed.category == null || parsed.category!.trim().isEmpty);
        if (missingCategory) {
          await askCategory(parsed, heard.id, heard.createdAt);
          return;
        }
        final prefs = await SharedPreferences.getInstance();
        await promptConfirm(
          parsed,
          source: 'voice',
          autoSave: prefs.getBool('voice_auto_save') ?? false,
          messageId: heard.id,
        );
      } else {
        await handleTextRef(result, heard.id, heard.createdAt);
      }
    }

    Future<void> startVoice() async {
      clearReplies();
      voiceText.value = '';
      voiceLevel.value = 0;
      isListening.value = true;
      HapticFeedback.mediumImpact();
      try {
        await VoiceService.instance.startListening(
          onPartialResult: (t) {
            if (context.mounted) voiceText.value = t;
          },
          onSoundLevel: (l) {
            if (context.mounted) voiceLevel.value = l;
          },
          // Also fires when it stops by itself: silence, final result, error.
          onDone: () {
            if (!context.mounted) return;
            HapticFeedback.lightImpact();
            endVoiceUi();
          },
          onResult: handleVoiceResult,
        );
      } catch (e) {
        endVoiceUi();
        if (context.mounted) {
          final msg = e.toString().replaceFirst('Exception: ', '');
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(msg),
              action: VoiceService.instance.needsSettings
                  ? SnackBarAction(
                      label: tr('Pengaturan', 'Settings'),
                      onPressed: VoiceService.instance.openSettings,
                    )
                  : null,
            ),
          );
        }
      }
    }

    // Selesai: stop and let the recognizer deliver what it heard.
    Future<void> finishVoice() async {
      try {
        await VoiceService.instance.stopListening();
      } catch (_) {}
    }

    // Batal: discard everything.
    Future<void> cancelVoice() async {
      try {
        await VoiceService.instance.cancelListening();
      } catch (_) {}
      endVoiceUi();
    }

    // Initialize
    useEffect(() {
      Future<void> init() async {
        final savedGroupId = ActiveSpace.instance.groupId.value;

        final gs = await DBService.instance.getGroups();
        groupsState.value = gs;

        if (savedGroupId != null && gs.any((g) => g.id == savedGroupId)) {
          selectedGroupId.value = savedGroupId;
        }

        final list = await DBService.instance.getMessagesForGroup(
          selectedGroupId.value,
        );
        setMessages(list);

        await subscribeRealtime(selectedGroupId.value);
        await catchUpMessages();
        await refreshSmartHints(selectedGroupId.value);
      }

      init();

      return () {
        realtimeChannel.value?.unsubscribe();
        autoConfirmTimer.value?.cancel();
      };
    }, []);

    // Follow the shared "Dicatat ke" choice when it is changed on another tab.
    // Taps in this screen set selectedGroupId first, so they land here as a
    // no-op and are handled by their own handlers.
    useEffect(() {
      Future<void> follow() async {
        final id = ActiveSpace.instance.groupId.value;
        if (id == selectedGroupId.value) return;
        selectedGroupId.value = id;
        setMessages(await DBService.instance.getMessagesForGroup(id));
        await subscribeRealtime(id);
        await catchUpMessages();
        await refreshSmartHints(id);
      }

      void onChanged() => unawaited(follow());
      ActiveSpace.instance.groupId.addListener(onChanged);
      return () => ActiveSpace.instance.groupId.removeListener(onChanged);
    }, const []);

    // Process an OCR receipt or QRIS / e-wallet transfer screenshot
    Future<void> handleReceiptData(ReceiptData receipt) async {
      if (!context.mounted) return;
      double totalAmount = receipt.totalAmount;
      if (receipt.items.isNotEmpty) {
        final itemsTotal = receipt.items.fold<double>(
          0,
          (sum, item) => sum + item.price,
        );
        final selection = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Preview Struk', 'Receipt Preview')),
            content: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('${tr('Toko', 'Merchant')}: ${receipt.merchantName}'),
                  const SizedBox(height: 8),
                  Text(
                    '${tr('Total Struk', 'Receipt Total')}: ${formatCurrency(receipt.totalAmount)}',
                  ),
                  Text(
                    '${tr('Total Item', 'Items Total')}: ${formatCurrency(itemsTotal)}',
                  ),
                  const SizedBox(height: 12),
                  Text(tr('Item (ringkas):', 'Items (summary):')),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 200,
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: receipt.items.length > 10
                          ? 10
                          : receipt.items.length,
                      itemBuilder: (c, i) {
                        final it = receipt.items[i];
                        return Text(
                          '- ${it.name} (${formatCurrency(it.price)})',
                        );
                      },
                    ),
                  ),
                  if (receipt.items.length > 10)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        tr('...dan item lainnya', '...and more items'),
                        style: TextStyle(
                          fontSize: 11,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'cancel'),
                child: Text(tr('Batal', 'Cancel')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'items'),
                child: Text(tr('Pakai Total Item', 'Use Items Total')),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, 'receipt'),
                child: Text(tr('Pakai Total Struk', 'Use Receipt Total')),
              ),
            ],
          ),
        );

        if (selection == 'cancel' || selection == null) {
          return;
        }
        if (selection == 'items') {
          totalAmount = itemsTotal;
        }
      }

      if (!context.mounted) return;
      if (totalAmount <= 0) {
        await sendSystemReply(
          tr(
            'Nominal struk belum terbaca. Ketik nominalnya di bawah (mis. "${receipt.merchantName} 35rb").',
            'Receipt amount was not detected. Type the amount below (e.g. "${receipt.merchantName} 15").',
          ),
          groupId: selectedGroupId.value,
        );
        return;
      }

      final activeSpec = CurrencyService.instance.spec.value;
      final isWholeTotal =
          (totalAmount - totalAmount.truncateToDouble()).abs() < 0.005;
      final total = isWholeTotal
          ? totalAmount.toStringAsFixed(0)
          : totalAmount.toStringAsFixed(2);
      final dateText = receipt.date != null
          ? ' ${tr('pada', 'on')} ${receipt.date}'
          : '';
      final ocrText =
          '${tr('Belanja', 'Shopping')} ${receipt.merchantName} ${activeSpec.symbol}$total$dateText';
      final parsed = await ParserService.instance.parseText(
        ocrText,
        groupId: selectedGroupId.value,
      );

      final ocrParsed =
          parsed ??
          ParsedTransaction(
            amount: totalAmount,
            currency: activeSpec.code,
            category: tr('Belanja', 'Shopping'),
            description: ocrText,
            isIncome: false,
            type: 'expense',
          );

      await promptConfirm(ocrParsed, source: 'ocr', autoSave: true);
    }

    // Consume shared QRIS / receipt screenshot or forwarded text sent from outside the app
    useEffect(() {
      Future<void> consumeShared() async {
        final shared = ShareImportService.instance.takePending();
        if (shared == null || !context.mounted) return;
        if (shared.kind == SharedPayloadKind.text) {
          await sendMessage(shared.value);
          return;
        }
        try {
          final receipt = await OCRService.instance.scanFilePath(shared.value);
          await handleReceiptData(receipt);
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr(
                    'Gagal membaca gambar yang dibagikan: $e',
                    'Failed to read shared image: $e',
                  ),
                ),
              ),
            );
          }
        }
      }

      void onShared() => unawaited(consumeShared());
      ShareImportService.instance.pending.addListener(onShared);
      WidgetsBinding.instance.addPostFrameCallback((_) => onShared());
      return () => ShareImportService.instance.pending.removeListener(onShared);
    }, const []);

    // A pending question belongs to the chat it was asked in.
    useEffect(() {
      replyTarget.value = null;
      pendingConfirm.value = null;
      pendingBatch.value = null;
      batchCard.value = null;
      pendingDelete.value = null;
      pendingCategory.value = null;
      pendingAmount.value = null;
      pendingEditAmount.value = null;
      autoConfirmTimer.value?.cancel();
      clearReplies();
      return null;
    }, [selectedGroupId.value]);

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Chat Keuangan', 'Finance Chat')),
        actions: [
          // Network & Sync Status Indicator. Only an account syncs (and only
          // Group records at that), so a guest sees no cloud icon or Sync
          // button that would suggest a cloud copy exists.
          if (AuthService.instance.isLoggedIn)
            ChatSyncStatus(syncStream: syncStream),

          if (selectedGroupId.value != null)
            GroupLockIcon(groupId: selectedGroupId.value!),
          if (selectedGroupId.value != null)
            IconButton(
              icon: const CoinVloIcon(CoinVloIconKind.settings, size: 22),
              tooltip: tr('Pengaturan grup', 'Group settings'),
              onPressed: () async {
                final deleted = await Navigator.of(context).push<bool>(
                  MaterialPageRoute(
                    builder: (_) => GroupSettingsScreen(
                      groupId: selectedGroupId.value!,
                      currentUserId: AuthService.instance.userId,
                    ),
                  ),
                );
                if (deleted == true) {
                  final gs2 = await DBService.instance.getGroups();
                  groupsState.value = gs2;
                  selectedGroupId.value = null;
                  await ActiveSpace.instance.select(null);
                  final list = await DBService.instance.getMessagesForGroup(
                    null,
                  );
                  setMessages(list);
                  await subscribeRealtime(null);
                }
              },
            ),
        ],
      ),
      body: Column(
        children: [
          // Chat selector (Personal + Groups)
          ChatSpaceBar(
            groups: groupsState.value,
            selectedGroupId: selectedGroupId.value,
            onGroupsChanged: (gs) => groupsState.value = gs,
            onSelect: (id, {bool catchUp = false}) async {
              selectedGroupId.value = id;
              await ActiveSpace.instance.select(id);
              final list = await DBService.instance.getMessagesForGroup(id);
              setMessages(list);
              await subscribeRealtime(id);
              if (catchUp) await catchUpMessages();
            },
          ),

          const PendingSuggestionsBanner(),

          // Messages list
          Expanded(
            child: messagesState.value.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 64,
                            height: 64,
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.primary.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(21),
                            ),
                            alignment: Alignment.center,
                            child: CoinVloIcon(
                              CoinVloIconKind.chat,
                              color: Theme.of(context).colorScheme.primary,
                              size: 32,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            tr('Catat dengan mengetik', 'Record by typing'),
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            tr(
                              'Tulis seperti chat biasa, lalu aku catat. Coba salah satu:',
                              'Write like a normal chat and I\'ll record it. Try one:',
                            ),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                          ),
                          const SizedBox(height: 16),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              for (final example
                                  in LocaleService.instance.isIndonesian
                                      ? const [
                                          'makan siang 35rb',
                                          'gaji bulan ini 7jt',
                                          'bensin 50rb kemarin',
                                          'kopi 2x 25rb',
                                          'ngopi 20k semalam',
                                          'anggaran makan 1jt',
                                        ]
                                      : const [
                                          'lunch 15',
                                          'salary this month 3500',
                                          'gas 30 yesterday',
                                          'coffee 2x 5',
                                          'coffee 5k last night',
                                          'budget food 1000',
                                        ])
                                ActionChip(
                                  label: Text(example),
                                  onPressed: () {
                                    controller.value = TextEditingValue(
                                      text: example,
                                      selection: TextSelection.collapsed(
                                        offset: example.length,
                                      ),
                                    );
                                  },
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  )
                : AnimatedList(
                    key: listKey.value,
                    controller: scrollController,
                    reverse: true,
                    initialItemCount: messagesState.value.length,
                    itemBuilder: (context, index, animation) {
                      final msg = messagesState.value[index];
                      // Typed by, or a reply to, someone else in the group.
                      final fromOther =
                          msg.userId != null &&
                          msg.userId!.isNotEmpty &&
                          msg.userId != AuthService.instance.userId;
                      final isMe = !msg.isSystem && !fromOther;
                      final showDate =
                          index == messagesState.value.length - 1 ||
                          (index < messagesState.value.length - 1 &&
                              !isSameDay(
                                msg.createdAt,
                                messagesState.value[index + 1].createdAt,
                              ));

                      final card = richCards.value[msg.id] ?? storedCard(msg);
                      return SizeTransition(
                        sizeFactor: animation,
                        child: ChatMessageItem(
                          msg: msg,
                          isMe: isMe,
                          fromOther: fromOther,
                          showDate: showDate,
                          inGroup: selectedGroupId.value != null,
                          card: card,
                          onQuote: () => quoteReplyMessage(msg),
                          onDeleteConfirmed: () async {
                            await DBService.instance.deleteMessage(msg.id);
                            final idx = messagesState.value.indexWhere(
                              (m) => m.id == msg.id,
                            );
                            if (idx != -1) {
                              messagesState.value = messagesState.value
                                  .where((m) => m.id != msg.id)
                                  .toList();
                              listKey.value.currentState?.removeItem(
                                idx,
                                (context, animation) => const SizedBox.shrink(),
                                duration: const Duration(milliseconds: 300),
                              );
                            }
                          },
                        ),
                      );
                    },
                  ),
          ),

          if (replyTarget.value != null)
            ChatReplyBar(
              title: replyTarget.value!['title'] as String,
              subtitle: replyTarget.value!['subtitle'] as String,
              onClose: () => replyTarget.value = null,
            ),

          if (isListening.value)
            ListeningPanel(
              level: voiceLevel,
              transcript: voiceText,
              onFinish: finishVoice,
              onCancel: cancelVoice,
            ),
          QuickReplyBar(
            replies: quickReplies.value.isNotEmpty || isListening.value
                ? quickReplies.value
                : [
                    for (final habit in habitTemplates.value)
                      QuickReply(
                        '⚡ ${habit.label}',
                        onTap: () => sendMessage(habit.chatPhrase),
                      ),
                    QuickReply(
                      tr('✅ Aman jajan?', '✅ Safe to spend?'),
                      onTap: () => sendMessage(
                        tr(
                          'aman jajan berapa hari ini?',
                          'safe to spend today',
                        ),
                      ),
                    ),
                    QuickReply(
                      tr('📊 Ringkasan bulan ini', '📊 This month'),
                      onTap: () => sendMessage(
                        tr('ringkasan bulan ini', 'summary this month'),
                      ),
                    ),
                    QuickReply(
                      openIouCount.value > 0
                          ? tr(
                              '🤝 Piutang (${openIouCount.value})',
                              '🤝 IOUs (${openIouCount.value})',
                            )
                          : tr('🤝 Piutang', '🤝 IOUs'),
                      onTap: () => sendMessage(tr('cek piutang', 'check ious')),
                    ),
                    QuickReply(
                      tr('📄 PDF bulan ini', '📄 Monthly PDF'),
                      onTap: () => sendMessage(
                        tr(
                          'buat laporan pdf bulan ini',
                          'export pdf this month',
                        ),
                      ),
                    ),
                    QuickReply(
                      tr('⚖️ Koreksi saldo', '⚖️ Sync balance'),
                      onTap: () {
                        final prefix = tr('saldo ', 'balance ');
                        controller.value = TextEditingValue(
                          text: prefix,
                          selection: TextSelection.collapsed(
                            offset: prefix.length,
                          ),
                        );
                      },
                    ),
                    QuickReply(
                      tr('💡 Talangin teman', '💡 Spot a friend'),
                      onTap: () {
                        final prefix = tr('talangin ', 'spotted ');
                        controller.value = TextEditingValue(
                          text: prefix,
                          selection: TextSelection.collapsed(
                            offset: prefix.length,
                          ),
                        );
                      },
                    ),
                  ],
          ),

          // Input bar
          ChatInputBar(
            controller: controller,
            scrollController: inputScrollController,
            isListening: isListening.value,
            inGroup: selectedGroupId.value != null,
            groupName: groupsState.value
                .where((g) => g.id == selectedGroupId.value)
                .map((g) => g.name)
                .firstOrNull,
            onVoice: () => isListening.value ? finishVoice() : startVoice(),
            onScanChoice: (choice) async {
              if (!context.mounted) return;

              if (choice == 'csv') {
                final count = await pickAndImportStatementCsv(
                  context,
                  groupId: selectedGroupId.value,
                );
                if (count > 0 && context.mounted) {
                  await sendSystemReply(
                    tr(
                      '✅ Berhasil mengimpor $count transaksi dari file mutasi CSV.',
                      '✅ Imported ${enCount(count, 'transaction')} from CSV statement.',
                    ),
                    groupId: selectedGroupId.value,
                  );
                  unawaited(refreshSmartHints());
                }
                return;
              }

              try {
                final receipt = choice == 'camera'
                    ? await OCRService.instance.scanFromCamera()
                    : await OCRService.instance.scanFromGallery();

                if (receipt == null || !context.mounted) return;
                await handleReceiptData(receipt);
              } catch (e) {
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        tr(
                          'Gagal membaca struk: $e',
                          'Failed to read receipt: $e',
                        ),
                      ),
                    ),
                  );
                }
              }
            },
            onSend: sendMessage,
          ),
        ],
      ),
    );
  }
}

/// Confirmation card for a saved transaction: what was recorded, at a glance.

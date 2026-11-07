import 'package:catatan_keuangan_pintar/widgets/listening_panel.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:catatan_keuangan_pintar/screens/transaction_history_screen.dart';
import 'package:catatan_keuangan_pintar/widgets/chat_cards.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/widgets/quick_replies.dart';
import 'package:catatan_keuangan_pintar/services/parser_utils.dart'
    show parseAmount;
import 'package:catatan_keuangan_pintar/services/chat_logic.dart';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:uuid/uuid.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/voice_service.dart';
import 'package:catatan_keuangan_pintar/services/ocr_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/screens/group_settings.dart';
import 'package:catatan_keuangan_pintar/screens/accept_invite.dart';
import 'package:intl/intl.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class ChatScreen extends HookWidget {
  const ChatScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final uuid = const Uuid();
    final controller = useTextEditingController();
    final nf = NumberFormat('#,##0', 'id');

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
    final pendingCategory = useRef<Map<String, dynamic>?>(null);
    final pendingAmount = useRef<Map<String, dynamic>?>(null);
    final pendingEditAmount = useRef<Map<String, dynamic>?>(null);
    final richCards = useRef<Map<String, ChatCardData>>({});
    final batchCard = useRef<BatchCardData?>(null);

    const prefKeySelectedGroup = 'selectedGroupId';

    // Helper: check if same day
    bool _isSameDay(DateTime a, DateTime b) {
      return a.year == b.year && a.month == b.month && a.day == b.day;
    }

    // Helper: format date separator
    String _formatDateSeparator(DateTime date) {
      final now = DateTime.now();
      final yesterday = now.subtract(const Duration(days: 1));

      if (_isSameDay(date, now)) {
        return 'Hari Ini';
      } else if (_isSameDay(date, yesterday)) {
        return 'Kemarin';
      } else {
        return DateFormat('EEEE, dd MMMM yyyy', 'id').format(date);
      }
    }

    // Helper: send system reply
    Future<void> sendSystemReply(
      String reply, {
      TransactionModel? tx,
      ChatCardData? card,
      String? groupId,
    }) async {
      if (!context.mounted) return;

      final sysMsg = Message(
        id: uuid.v4(),
        text: reply,
        createdAt: DateTime.now(),
        parsedTransaction: tx,
        isSystem: true,
        groupId: groupId,
        userId: AuthService.instance.userId,
      );
      await DBService.instance.insertMessage(sysMsg);

      // Group chat is shared, including the app's replies to what you typed.
      if (groupId != null) {
        AutoSyncService.instance.syncMessage(sysMsg);
      }

      // The text stays the stored/synced fallback; the card is in-memory only.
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

        final payloads = <Map<String, dynamic>>[];
        for (final r in rows) {
          final uid = (r as Map)['user_id']?.toString();
          if (uid == null || uid == AuthService.instance.userId) continue;

          payloads.add({
            'id': uuid.v4(),
            'user_id': uid,
            'title': 'Pesan baru di grup',
            'body': text.length > 80 ? '${text.substring(0, 80)}...' : text,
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
          final data = payload.newRecord;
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

    // Realtime only delivers while the app is awake. Fetch what arrived while
    // it was closed or in the background, then redraw the list.
    Future<void> catchUpMessages() async {
      final gid = selectedGroupId.value;
      if (gid == null) return;
      try {
        final rows = await Supabase.instance.client
            .from('messages')
            .select()
            .eq('group_id', gid)
            .isFilter('deleted_at', null)
            .order('created_at', ascending: false)
            .limit(200)
            .timeout(const Duration(seconds: 8));

        final known = {for (final m in messagesState.value) m.id};
        var added = false;
        for (final r in rows) {
          final id = r['id']?.toString();
          if (id == null || known.contains(id)) continue;
          await DBService.instance.insertMessage(
            Message(
              id: id,
              text: r['text']?.toString() ?? '',
              createdAt:
                  DateTime.tryParse(
                    r['created_at']?.toString() ?? '',
                  )?.toLocal() ??
                  DateTime.now(),
              isSystem: r['is_system'] == true,
              groupId: gid,
              userId: r['user_id']?.toString(),
            ),
          );
          added = true;
        }
        if (!added || !context.mounted || selectedGroupId.value != gid) return;

        final list = await DBService.instance.getMessagesForGroup(gid);
        messagesState.value = list.reversed.toList();
        // A new key makes the animated list start over with the new length.
        listKey.value = GlobalKey<AnimatedListState>();
      } catch (_) {}
    }

    // iOS drops the realtime connection in the background: reconnect and
    // catch up when the app comes back.
    useOnAppLifecycleStateChange((previous, state) {
      if (state != AppLifecycleState.resumed) return;
      final gid = selectedGroupId.value;
      if (gid == null) return;
      unawaited(() async {
        await subscribeRealtime(gid);
        await catchUpMessages();
      }());
    });

    // Helper: determine scope based on selected group
    String _currentScope() {
      return selectedGroupId.value != null ? 'group' : 'personal';
    }

    // Helper: save parsed transaction
    Future<List<TransactionModel>> saveParsed(
      ParsedTransaction parsedPart,
      String messageId,
      DateTime timestamp,
    ) async {
      final descLower = (parsedPart.description ?? '').toLowerCase();
      final isAssetType =
          parsedPart.type == 'saving' || parsedPart.type == 'investment';
      final withdrawalPhrases = [
        'ambil',
        'dari',
        'tarik',
        'pakai',
        'gunakan',
        'ambil dari',
      ];
      final isWithdrawal =
          isAssetType && withdrawalPhrases.any((p) => descLower.contains(p));
      final scope = _currentScope();

      if (isWithdrawal) {
        final assetOutType = '${parsedPart.type}_out';
        final assetTx = TransactionModel(
          id: uuid.v4(),
          messageId: messageId,
          amount: parsedPart.amount,
          currency: parsedPart.currency ?? 'IDR',
          category:
              parsedPart.category ??
              (parsedPart.type == 'saving' ? 'Tabungan' : 'Investasi'),
          description: parsedPart.description,
          date: parsedPart.date ?? timestamp,
          createdAt: timestamp,
          isIncome: false,
          type: assetOutType,
          scope: scope,
          groupId: selectedGroupId.value,
        );
        await DBService.instance.insertTransaction(assetTx);
        // Auto-sync to cloud
        AutoSyncService.instance.syncTransaction(assetTx);

        final cashTx = TransactionModel(
          id: uuid.v4(),
          messageId: messageId,
          amount: parsedPart.amount,
          currency: parsedPart.currency ?? 'IDR',
          category: 'Transfer dari ${parsedPart.type}',
          description:
              'Transfer dari ${parsedPart.type}: ${parsedPart.description}',
          date: parsedPart.date ?? timestamp,
          createdAt: timestamp,
          isIncome: false,
          type: 'transfer_in',
          scope: scope,
          groupId: selectedGroupId.value,
        );
        await DBService.instance.insertTransaction(cashTx);
        // Auto-sync to cloud
        AutoSyncService.instance.syncTransaction(cashTx);
        return [assetTx, cashTx];
      } else {
        final tx = TransactionModel(
          id: uuid.v4(),
          messageId: messageId,
          amount: parsedPart.amount,
          currency: parsedPart.currency ?? 'IDR',
          category: parsedPart.category,
          description: parsedPart.description,
          date: parsedPart.date ?? timestamp,
          createdAt: timestamp,
          isIncome: parsedPart.isIncome,
          type: parsedPart.type,
          scope: scope,
          groupId: selectedGroupId.value,
        );
        await DBService.instance.insertTransaction(tx);
        // Auto-sync to cloud
        AutoSyncService.instance.syncTransaction(tx);
        return [tx];
      }
    }

    // Forward references: these flows call each other in cycles (answering a
    // question can re-ask it), and Dart needs declaration before use.
    late Future<void> Function(
      ParsedTransaction, {
      required String source,
      bool autoSave,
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
      final suggestion = suggestCategory(
        await loadLearned(),
        p.description ?? text,
      );
      if (suggestion == null || suggestion == p.category) return p;
      return p.copyWith(category: suggestion);
    }

    void setReplies(List<QuickReply> replies) => quickReplies.value = replies;

    void clearReplies() {
      if (quickReplies.value.isNotEmpty) quickReplies.value = <QuickReply>[];
    }

    // Re-render bubbles after a card's data changed in place.
    void refreshMessages() => messagesState.value = [...messagesState.value];

    // Re-read a transaction into every list card that shows it (or drop the
    // row when it was deleted).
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
      if (changed) refreshMessages();
    }

    // Shows the tapped option as the user's own message (local only).
    Future<void> echoUser(String text) async {
      final msg = Message(
        id: uuid.v4(),
        text: text,
        createdAt: DateTime.now(),
        parsedTransaction: null,
        isSystem: false,
        groupId: selectedGroupId.value,
      );
      await DBService.instance.insertMessage(msg);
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
      bool primary = false,
      bool destructive = false,
    }) {
      return QuickReply(
        label,
        icon: icon,
        primary: primary,
        destructive: destructive,
        onTap: () => runQuick(label, action),
      );
    }

    String typeLabelOf(ParsedTransaction p) => p.type == 'saving'
        ? 'Tabungan'
        : p.type == 'investment'
        ? 'Investasi'
        : (p.isIncome ? 'Pemasukan' : 'Pengeluaran');

    String savedLine(ParsedTransaction p) {
      final cat = (p.category?.trim().isNotEmpty ?? false)
          ? ' · ${p.category}'
          : '';
      final date = (p.date != null && !_isSameDay(p.date!, DateTime.now()))
          ? ' · ${DateFormat('d MMM', 'id').format(p.date!)}'
          : '';
      return '✓ Tercatat: ${typeLabelOf(p)} ${formatRupiah(p.amount)}$cat$date';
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
        if (income > 0) 'masuk ${formatRupiah(income)}',
        if (expense > 0 || income == 0) 'keluar ${formatRupiah(expense)}',
        'saldo ${formatRupiah(balance)}',
      ];
      return 'Bulan ini · ${parts.join(' · ')}';
    }

    Future<void> sendHelp() async {
      const help =
          '❓ Aku belum mengerti pesan itu.\n\n'
          '📝 Coba tulis seperti:\n'
          '  • "makan siang 35rb"\n'
          '  • "gaji bulan ini 7jt"\n'
          '  • "bakso 15rb, es teh 5rb" (beberapa sekaligus)\n'
          '  • "tabung dana darurat 500rb"\n\n'
          '📊 Atau tanya:\n'
          '  • "ringkasan bulan ini"\n'
          '  • "daftar transaksi hari ini"\n'
          '  • "hapus transaksi terakhir"';
      await sendSystemReply(help, groupId: selectedGroupId.value);
    }

    // ---- After saving: undo / change category ----
    Future<void> undoSaved(List<String> ids) async {
      await DBService.instance.deleteTransactionsSoft(ids);
      for (final id in ids) {
        await refreshTx(id);
      }
      await sendSystemReply(
        '↩️ Dibatalkan. Transaksi dihapus.',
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
        '✓ Kategori diubah ke $name. Lain kali aku ingat.',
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
        'Pindahkan ke kategori apa?',
        groupId: selectedGroupId.value,
      );
      setReplies([
        for (final n in names) quick(n, () => changeCategoryTo(tx, text, n)),
        quick('Tidak jadi', () async {
          await sendSystemReply(
            'Oke, tidak diubah.',
            groupId: selectedGroupId.value,
          );
        }),
      ]);
    }

    List<QuickReply> afterSaveReplies(
      List<TransactionModel> txs,
      ParsedTransaction p,
    ) {
      final ids = txs.map((t) => t.id).toList();
      final canRecategorize =
          txs.length == 1 && (p.type == 'expense' || p.type == 'income');
      return [
        quick('Urungkan', () => undoSaved(ids), icon: Icons.undo),
        if (canRecategorize)
          quick(
            'Ganti kategori',
            () => askChangeCategory(txs.first, p.description ?? ''),
            icon: Icons.sell_outlined,
          ),
      ];
    }

    // ---- Single transaction ----
    Future<void> saveSingle(
      ParsedTransaction parsed,
      String id,
      DateTime timestamp,
    ) async {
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
      setReplies(afterSaveReplies(txs, parsed));
    }

    // ---- Missing category: ask ----
    Future<void> cancelCategory() async {
      pendingCategory.value = null;
      await sendSystemReply(
        'Oke, tidak dicatat.',
        groupId: selectedGroupId.value,
      );
    }

    Future<void> pickCategory(String name) async {
      final pc = pendingCategory.value;
      if (pc == null) return;
      pendingCategory.value = null;
      final p = (pc['parsed'] as ParsedTransaction).copyWith(category: name);
      await learn(p.description ?? '', name);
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
        '${formatRupiah(p.amount)} ${p.isIncome ? 'dari' : 'untuk'} apa? Pilih kategori atau ketik sendiri.',
        groupId: selectedGroupId.value,
      );
      setReplies([
        for (final n in names) quick(n, () => pickCategory(n)),
        quick('Batal', cancelCategory, destructive: true),
      ]);
    }

    // ---- Missing amount: ask ----
    Future<void> notTransaction() async {
      pendingAmount.value = null;
      await sendSystemReply(
        'Oke 👍 Kalau mau mencatat, tulis seperti "makan siang 35rb".',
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
        'Aku belum menangkap nominalnya. Berapa jumlahnya?\nKetik angka (mis. 35rb) atau pilih:',
        groupId: selectedGroupId.value,
      );
      setReplies([
        for (final a in const ['10rb', '25rb', '50rb', '100rb'])
          quick(a, () => fillAmount(a)),
        quick('Bukan transaksi', notTransaction),
      ]);
    }

    // ---- Confirm (voice / OCR) ----
    Future<void> confirmYes() async {
      final pc = pendingConfirm.value;
      if (pc == null) return;
      autoConfirmTimer.value?.cancel();
      final p = pc['parsed'] as ParsedTransaction;
      pendingConfirm.value = null;
      final now = DateTime.now();
      final txs = await saveParsed(p, uuid.v4(), now);
      await sendSystemReply(
        '${savedLine(p)}\n${await monthLine(now)}',
        tx: txs.length == 1 ? txs.first : null,
        groupId: selectedGroupId.value,
      );
      setReplies(afterSaveReplies(txs, p));
    }

    Future<void> confirmEdit() async {
      final pc = pendingConfirm.value;
      if (pc == null) return;
      autoConfirmTimer.value?.cancel();
      final p = pc['parsed'] as ParsedTransaction;
      final source = pc['source'] as String;
      final edited = await showEditDialogRef(p);
      if (edited == null) {
        setReplies(confirmRepliesRef());
        return;
      }
      if (edited.category != null && edited.category != p.category) {
        await learn(p.description ?? '', edited.category!);
      }
      await promptConfirmRef(edited, source: source, autoSave: false);
    }

    Future<void> confirmCancel() async {
      autoConfirmTimer.value?.cancel();
      pendingConfirm.value = null;
      await sendSystemReply(
        'Oke, tidak disimpan.',
        groupId: selectedGroupId.value,
      );
    }

    List<QuickReply> confirmReplies() => [
      quick('Ya, simpan', confirmYes, primary: true),
      quick('Ubah', confirmEdit, icon: Icons.edit_outlined),
      quick('Batal', confirmCancel, destructive: true),
    ];
    confirmRepliesRef = confirmReplies;

    // ---- Batch ----
    Future<void> batchSave() async {
      final pb = pendingBatch.value;
      if (pb == null) return;
      final batch = pb['batch'] as List<ParsedTransaction>;
      pendingBatch.value = null;
      final now = DateTime.now();
      final ids = <String>[];
      for (final p in batch) {
        final txs = await saveParsed(p, uuid.v4(), now);
        ids.addAll(txs.map((t) => t.id));
      }
      await sendSystemReply(
        '✓ ${batch.length} transaksi tersimpan.\n${await monthLine(now)}',
        groupId: selectedGroupId.value,
      );
      setReplies([
        quick('Urungkan semua', () => undoSaved(ids), icon: Icons.undo),
      ]);
    }

    Future<void> batchCancel() async {
      pendingBatch.value = null;
      await sendSystemReply(
        'Oke, batch tidak disimpan.',
        groupId: selectedGroupId.value,
      );
    }

    List<QuickReply> batchReplies() => [
      quick('Simpan semua', batchSave, primary: true),
      quick('Batal', batchCancel, destructive: true),
    ];

    Future<void> batchRemove(int index) async {
      final pb = pendingBatch.value;
      if (pb == null) return;
      final batch = [...(pb['batch'] as List<ParsedTransaction>)];
      if (index < 0 || index >= batch.length) return;
      batch.removeAt(index);
      if (batch.isEmpty) {
        pendingBatch.value = null;
        clearReplies();
        await sendSystemReply(
          'Semua item dihapus, tidak ada yang disimpan.',
          groupId: selectedGroupId.value,
        );
        return;
      }
      pendingBatch.value = {'batch': batch};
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
          'Nomor $n tidak ada. Pilih 1-${batch.length}.',
          groupId: selectedGroupId.value,
        );
        setReplies(batchReplies());
        return;
      }
      final edited = await showEditDialogRef(batch[n - 1]);
      if (edited != null) {
        final newBatch = [...batch];
        newBatch[n - 1] = edited;
        pendingBatch.value = {'batch': newBatch};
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
          'Tidak ada transaksi untuk dihapus.',
          groupId: selectedGroupId.value,
        );
        return;
      }
      await DBService.instance.deleteTransactionsSoft(ids);
      for (final id in ids) {
        await refreshTx(id);
      }
      await sendSystemReply(
        '✓ ${ids.length} transaksi dihapus.\n${await monthLine(DateTime.now())}',
        groupId: selectedGroupId.value,
      );
    }

    Future<void> deleteCancel() async {
      pendingDelete.value = null;
      await sendSystemReply(
        'Oke, tidak ada yang dihapus.',
        groupId: selectedGroupId.value,
      );
    }

    List<QuickReply> deleteReplies() => [
      quick('Ya, hapus', deleteYes, destructive: true),
      quick('Batal', deleteCancel),
    ];

    // ---- Edit a saved transaction from a list card ----
    Future<void> applyNewAmount(String id, double amount) async {
      pendingEditAmount.value = null;
      await DBService.instance.updateTransactionAmount(id, amount);
      await refreshTx(id);
      await sendSystemReply(
        '✓ Nominal diubah menjadi ${formatRupiah(amount)}.',
        groupId: selectedGroupId.value,
      );
    }

    Future<void> askNewAmount(TransactionModel tx) async {
      pendingEditAmount.value = {'id': tx.id};
      await sendSystemReply(
        'Nominal baru untuk ${transactionTitle(tx)}? Ketik angka (mis. 40rb).',
        groupId: selectedGroupId.value,
      );
      setReplies([
        quick('Batal', () async {
          pendingEditAmount.value = null;
          await sendSystemReply(
            'Oke, tidak diubah.',
            groupId: selectedGroupId.value,
          );
        }, destructive: true),
      ]);
    }

    Future<void> confirmDeleteOne(TransactionModel tx) async {
      pendingDelete.value = {
        'ids': <String>[tx.id],
        'txs': [tx],
      };
      await sendSystemReply(
        'Hapus transaksi ini?',
        card: DeleteCardData(txs: [tx]),
        groupId: selectedGroupId.value,
      );
      setReplies(deleteReplies());
    }

    Future<void> openTxActions(TransactionModel tx) async {
      final canRecategorize =
          tx.type == null || tx.type == 'expense' || tx.type == 'income';
      await sendSystemReply(
        '${transactionTitle(tx)} · ${formatRupiah(tx.amount)}. Mau diapakan?',
        groupId: selectedGroupId.value,
      );
      setReplies([
        if (canRecategorize)
          quick(
            'Ganti kategori',
            () => askChangeCategory(tx, tx.description ?? ''),
            icon: Icons.sell_outlined,
          ),
        quick(
          'Ubah nominal',
          () => askNewAmount(tx),
          icon: Icons.edit_outlined,
        ),
        quick(
          'Hapus',
          () => confirmDeleteOne(tx),
          icon: Icons.delete_outline,
          destructive: true,
        ),
        QuickReply('Tutup', onTap: clearReplies),
      ]);
    }

    // ---- Typed answers to a pending question ----
    // Returns true when [text] answered a pending question. Anything else is
    // a new message: the unfinished one is dropped (and the user is told).
    Future<bool> handlePendingReply(String text) async {
      Future<void> dropped(String what) => sendSystemReply(
        '$what tidak disimpan.',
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
            await dropped('Transaksi sebelumnya');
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
              'Pakai tombol "Ubah #N", atau ketik "edit 1" untuk item pertama.',
              groupId: selectedGroupId.value,
            );
            setReplies(batchReplies());
            return true;
          case ReplyKind.other:
            pendingBatch.value = null;
            await dropped('Batch sebelumnya');
        }
      }

      if (pendingDelete.value != null) {
        // "hapus" alone confirms; "hapus transaksi terakhir" is a new command.
        final exactHapus = text.trim().toLowerCase() == 'hapus';
        final kind = exactHapus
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
              'Penghapusan sebelumnya dibatalkan.',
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
        await dropped('Transaksi sebelumnya');
      }

      if (pendingEditAmount.value != null) {
        if (classifyReply(text) == ReplyKind.cancel) {
          pendingEditAmount.value = null;
          await sendSystemReply(
            'Oke, tidak diubah.',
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
    }) async {
      if (!context.mounted) return;

      final label = parsedPart.type == 'saving'
          ? 'Tabungan'
          : parsedPart.type == 'investment'
          ? 'Investasi'
          : (parsedPart.isIncome ? 'Pendapatan' : 'Pengeluaran');
      final dateLabel = parsedPart.date != null
          ? DateFormat('dd MMM yyyy', 'id').format(parsedPart.date!)
          : 'hari ini';
      final catLabel = parsedPart.category ?? '-';

      // Check if account is mentioned
      String accountInfo = '';
      if (parsedPart.accountId != null || parsedPart.accountName != null) {
        final accName = parsedPart.accountName ?? 'Unknown';
        accountInfo = '\n- Sumber Dana: $accName';
      } else {
        accountInfo = '\n- Sumber Dana: (tidak disebutkan)';
      }

      pendingConfirm.value = {'parsed': parsedPart, 'source': source};
      autoConfirmTimer.value?.cancel();

      await sendSystemReply(
        'Saya tangkap:\n'
        '- Tipe: $label\n'
        '- Nominal: Rp ${nf.format(parsedPart.amount)}\n'
        '- Kategori: $catLabel\n'
        '- Tanggal: $dateLabel'
        '$accountInfo\n'
        'Simpan transaksi ini?'
        '${autoSave ? '\nJika tidak ada respon dalam 5 detik, transaksi akan disimpan otomatis.' : ''}',
        groupId: selectedGroupId.value,
      );
      setReplies(confirmReplies());

      if (autoSave) {
        final msgId = uuid.v4();
        final ts = DateTime.now();
        autoConfirmTimer.value = Timer(const Duration(seconds: 5), () async {
          if (pendingConfirm.value != null &&
              pendingConfirm.value!['source'] == source) {
            final p = pendingConfirm.value!['parsed'] as ParsedTransaction;
            await saveParsed(p, msgId, ts);
            pendingConfirm.value = null;
            final label = source == 'voice'
                ? 'Voice'
                : source == 'ocr'
                ? 'OCR'
                : 'Chat';
            await sendSystemReply(
              'Transaksi $label disimpan otomatis karena tidak ada konfirmasi dalam 5 detik.',
              groupId: selectedGroupId.value,
            );
          }
        });
      }
    }

    promptConfirmRef = promptConfirm;

    // Helper: batch summary
    String batchSummary(List<ParsedTransaction> list) {
      final sb = StringBuffer();
      sb.writeln('Saya tangkap ${list.length} transaksi:');
      var i = 1;
      for (final p in list) {
        final label = p.type == 'saving'
            ? 'Tabungan'
            : p.type == 'investment'
            ? 'Investasi'
            : (p.isIncome ? 'Pendapatan' : 'Pengeluaran');
        final dateLabel = p.date != null
            ? DateFormat('dd MMM yyyy', 'id').format(p.date!)
            : 'hari ini';
        sb.writeln(
          '  ${i++}. $label - Rp ${nf.format(p.amount)} - ${p.category ?? '-'} - $dateLabel',
        );
      }
      sb.writeln(
        'Simpan semuanya? Pakai tombol di bawah, atau ketik "edit N" untuk ubah item ke-N.',
      );
      return sb.toString();
    }

    batchSummaryRef = batchSummary;

    // Helper: show edit dialog
    Future<ParsedTransaction?> showEditDialog(
      ParsedTransaction parsedPart,
    ) async {
      if (!context.mounted) return null;

      final amountCtrl = TextEditingController(
        text: parsedPart.amount.toStringAsFixed(0),
      );
      final categoryCtrl = TextEditingController(
        text: parsedPart.category ?? '',
      );
      final dateCtrl = TextEditingController(
        text: parsedPart.date != null
            ? DateFormat('dd/MM/yyyy').format(parsedPart.date!)
            : '',
      );
      String txTypeValue = parsedPart.type;

      final result = await showDialog<ParsedTransaction?>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setStateDialog) => AlertDialog(
            title: const Text('Edit Transaksi'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<String>(
                    value: txTypeValue,
                    decoration: const InputDecoration(labelText: 'Tipe'),
                    items: const [
                      DropdownMenuItem(
                        value: 'expense',
                        child: Text('Pengeluaran'),
                      ),
                      DropdownMenuItem(
                        value: 'income',
                        child: Text('Pendapatan'),
                      ),
                      DropdownMenuItem(
                        value: 'saving',
                        child: Text('Tabungan'),
                      ),
                      DropdownMenuItem(
                        value: 'investment',
                        child: Text('Investasi'),
                      ),
                    ],
                    onChanged: (v) =>
                        setStateDialog(() => txTypeValue = v ?? 'expense'),
                  ),
                  TextField(
                    controller: amountCtrl,
                    decoration: const InputDecoration(labelText: 'Nominal'),
                    keyboardType: TextInputType.number,
                  ),
                  TextField(
                    controller: categoryCtrl,
                    decoration: const InputDecoration(labelText: 'Kategori'),
                  ),
                  TextField(
                    controller: dateCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Tanggal (dd/MM/yyyy)',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(null),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                onPressed: () {
                  final editedAmount =
                      double.tryParse(
                        amountCtrl.text.replaceAll('.', '').replaceAll(',', ''),
                      ) ??
                      parsedPart.amount;
                  DateTime? editedDate;
                  if (dateCtrl.text.trim().isNotEmpty) {
                    final parts = dateCtrl.text.trim().split('/');
                    if (parts.length == 3) {
                      final d = int.tryParse(parts[0]) ?? 0;
                      final m = int.tryParse(parts[1]) ?? 0;
                      final y = int.tryParse(parts[2]) ?? DateTime.now().year;
                      if (d > 0 && m > 0) editedDate = DateTime(y, m, d);
                    }
                  }

                  final edited = ParsedTransaction(
                    amount: editedAmount,
                    currency: parsedPart.currency,
                    category: categoryCtrl.text.trim().isEmpty
                        ? parsedPart.category
                        : categoryCtrl.text.trim(),
                    description: parsedPart.description,
                    date: editedDate ?? parsedPart.date,
                    isIncome: txTypeValue == 'income',
                    type: txTypeValue,
                    scope: parsedPart.scope,
                  );
                  Navigator.of(ctx).pop(edited);
                },
                child: const Text('Simpan'),
              ),
            ],
          ),
        ),
      );
      return result;
    }

    showEditDialogRef = showEditDialog;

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
      if (await handlePendingReply(text)) return;
      await handleTextRef(text, id, timestamp);
    }

    // Parse and act on a message (not an answer to a pending question).
    Future<void> handleText(String text, String id, DateTime timestamp) async {
      // Parse as normal message using parseIntent to handle batch transactions and delete commands
      final intent = await ParserService.instance.parseIntent(text);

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
            '❌ Tidak ada transaksi yang cocok untuk dihapus.',
            groupId: selectedGroupId.value,
          );
          return;
        }

        // Prepare confirmation message
        final ids = txs.map((t) => t.id).toList();
        pendingDelete.value = {'ids': ids, 'txs': txs};

        final sb = StringBuffer();
        sb.writeln('⚠️ Perintah penghapusan terdeteksi!');
        sb.writeln('\nAnda akan menghapus ${txs.length} transaksi:');
        sb.writeln('');

        var i = 1;
        for (final t in txs) {
          final typeLabel =
              t.type ?? (t.isIncome ? 'Pendapatan' : 'Pengeluaran');
          sb.writeln(
            '  ${i++}. ${DateFormat('dd/MM/yyyy').format(t.date)} - '
            '${t.category ?? '-'} - '
            'Rp ${nf.format(t.amount)} - '
            '$typeLabel',
          );
          if (i > 20) break; // show max 20 transactions
        }

        if (txs.length > 20) {
          sb.writeln('  ...dan ${txs.length - 20} transaksi lainnya');
        }

        sb.writeln('');
        sb.writeln('Hapus transaksi ini?');

        await sendSystemReply(
          sb.toString(),
          card: DeleteCardData(txs: txs),
          groupId: selectedGroupId.value,
        );
        setReplies(deleteReplies());
        return;
      }

      // Handle summary/list query intents
      if (intent != null &&
          (intent['intent'] == 'summary' || intent['intent'] == 'list')) {
        final period = intent['period'] as Map<String, dynamic>?;
        DateTime start;
        DateTime end;
        String periodLabel = '';

        if (period != null &&
            period['start'] != null &&
            period['end'] != null) {
          start = period['start'] as DateTime;
          end = period['end'] as DateTime;
          periodLabel = (period['label'] as String?) ?? '';
        } else {
          // default to current month
          final now = DateTime.now();
          start = DateTime(now.year, now.month, 1);
          end = DateTime(
            now.year,
            now.month + 1,
            1,
          ).subtract(const Duration(milliseconds: 1));
          periodLabel = 'bulan ini';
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
            '📊 Ringkasan ${periodLabel.isNotEmpty ? periodLabel : 'periode'}:',
          );
          buffer.writeln('');
          buffer.writeln('  💰 Pendapatan: Rp ${nf.format(income)}');
          buffer.writeln('  💸 Pengeluaran: Rp ${nf.format(expense)}');
          buffer.writeln('  🏦 Tabungan: Rp ${nf.format(saving)}');
          buffer.writeln('  📈 Investasi: Rp ${nf.format(investment)}');
          buffer.writeln('  💵 Saldo bersih: Rp ${nf.format(balance)}');
          buffer.writeln('  📝 Total transaksi: $count');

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
              'Lihat transaksi',
              () => handleTextRef(
                'daftar transaksi ${periodLabel.isNotEmpty ? periodLabel : 'bulan ini'}',
                id,
                timestamp,
              ),
              icon: Icons.receipt_long_outlined,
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
              limit: 100,
            );

            if (rows.isNotEmpty) {
              final sb = StringBuffer();
              sb.writeln('');
              sb.writeln('💎 Detail Tabungan per Kategori:');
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
                sb.writeln('    Saldo: Rp ${nf.format(net)}');
                sb.writeln(
                  '    Masuk: Rp ${nf.format(deposits)} | Keluar: Rp ${nf.format(withdrawals)}',
                );
                sb.writeln('    $cnt transaksi | Terakhir: $lastDt');
                sb.writeln('');

                totalNet += net;
                totalDeposits += deposits;
                totalWithdrawals += withdrawals;
              }

              sb.writeln('─────────────────');
              sb.writeln('Total: Rp ${nf.format(totalNet)}');
              sb.writeln(
                'Masuk: Rp ${nf.format(totalDeposits)} | Keluar: Rp ${nf.format(totalWithdrawals)}',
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
              '📋 Tidak ada transaksi ditemukan untuk periode yang diminta.',
              groupId: selectedGroupId.value,
            );
          } else {
            final buffer = StringBuffer();
            buffer.writeln(
              '📋 Daftar Transaksi ${periodLabel.isNotEmpty ? '($periodLabel)' : ''}:',
            );
            buffer.writeln('');

            for (final t in txs) {
              final dateStr = DateFormat('dd/MM').format(t.date);
              final typeLabel =
                  t.type ?? (t.isIncome ? 'Pendapatan' : 'Pengeluaran');
              final icon = t.isIncome ? '💰' : '💸';

              buffer.writeln('$icon $dateStr - ${t.category ?? '-'}');
              buffer.writeln('   Rp ${nf.format(t.amount)} - $typeLabel');
            }

            if (!periodProvided &&
                txs.length == ((intent['count'] as int?) ?? 10)) {
              buffer.writeln('');
              buffer.writeln('...dan transaksi lainnya');
            }

            const maxRows = 10;
            final shownTxs = txs.take(maxRows).toList();
            await sendSystemReply(
              buffer.toString(),
              card: TxListCardData(
                title:
                    'Daftar transaksi${periodLabel.isNotEmpty ? ' · $periodLabel' : ''}',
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

      if (intent != null && intent['intent'] == 'create') {
        final transactions =
            (intent['transactions'] as List?)?.cast<ParsedTransaction>() ?? [];

        if (transactions.isEmpty) {
          await askAmountOrHelp(text, id, timestamp);
          return;
        }

        if (transactions.length > 1) {
          // Batch transactions - ask before saving
          pendingBatch.value = {'batch': transactions};
          final card = BatchCardData(
            items: [...transactions],
            onEdit: (i) {
              if (pendingBatch.value != null) batchEditRef(i + 1);
            },
            onRemove: (i) => batchRemove(i),
          );
          batchCard.value = card;
          await sendSystemReply(
            batchSummary(transactions),
            card: card,
            groupId: selectedGroupId.value,
          );
          setReplies(batchReplies());
          return;
        }

        var parsed = await applyLearned(transactions[0], text);
        final missingCategory =
            (parsed.type == 'expense' || parsed.type == 'income') &&
            (parsed.category == null || parsed.category!.trim().isEmpty);
        if (missingCategory) {
          await askCategory(parsed, id, timestamp);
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

      final parsed = await ParserService.instance.parseText(result);
      if (parsed != null) {
        final prefs = await SharedPreferences.getInstance();
        await promptConfirm(
          parsed,
          source: 'voice',
          autoSave: prefs.getBool('voice_auto_save') ?? false,
        );
      } else {
        await askAmountOrHelp(result, uuid.v4(), DateTime.now());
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
                      label: 'Pengaturan',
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
        final prefs = await SharedPreferences.getInstance();
        final savedGroupId = prefs.getString(prefKeySelectedGroup);

        final gs = await DBService.instance.getGroups();
        groupsState.value = gs;

        if (savedGroupId != null && gs.any((g) => g.id == savedGroupId)) {
          selectedGroupId.value = savedGroupId;
        }

        final list = await DBService.instance.getMessagesForGroup(
          selectedGroupId.value,
        );
        messagesState.value = list.reversed.toList();

        await subscribeRealtime(selectedGroupId.value);
        await catchUpMessages();
      }

      init();

      return () {
        realtimeChannel.value?.unsubscribe();
        autoConfirmTimer.value?.cancel();
      };
    }, []);

    // A pending question belongs to the chat it was asked in.
    useEffect(() {
      pendingConfirm.value = null;
      pendingBatch.value = null;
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
        title: const Text('Chat Keuangan'),
        actions: [
          // Network & Sync Status Indicator
          StreamBuilder<(bool, int)>(
            // Poll gently and rebuild only when the state actually changes.
            stream: Stream<(bool, int)>.periodic(
              const Duration(seconds: 3),
              (_) => (
                AutoSyncService.instance.isOnline,
                AutoSyncService.instance.pendingSyncCount,
              ),
            ).distinct(),
            initialData: (
              AutoSyncService.instance.isOnline,
              AutoSyncService.instance.pendingSyncCount,
            ),
            builder: (context, snapshot) {
              final isOnline = snapshot.data?.$1 ?? false;
              final pendingCount = snapshot.data?.$2 ?? 0;

              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Network status icon
                  Icon(
                    isOnline ? Icons.cloud_done : Icons.cloud_off,
                    color: isOnline
                        ? context.finance.income
                        : context.finance.gold,
                    size: 20,
                  ),

                  // Pending count badge
                  if (pendingCount > 0)
                    Container(
                      margin: const EdgeInsets.only(left: 4),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: context.finance.gold,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$pendingCount',
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.surface,
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),

                  // Manual sync button
                  IconButton(
                    icon: const Icon(Icons.sync, size: 20),
                    tooltip: 'Sinkronisasi manual',
                    onPressed: AutoSyncService.instance.isSyncing
                        ? null
                        : () async {
                            await AutoSyncService.instance.syncNow();
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text('Sinkronisasi selesai'),
                                  duration: Duration(seconds: 2),
                                ),
                              );
                            }
                          },
                  ),
                ],
              );
            },
          ),

          if (selectedGroupId.value != null)
            IconButton(
              icon: const Icon(Icons.settings),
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
                  final prefs = await SharedPreferences.getInstance();
                  await prefs.remove(prefKeySelectedGroup);
                  final list = await DBService.instance.getMessagesForGroup(
                    null,
                  );
                  messagesState.value = list.reversed.toList();
                  await subscribeRealtime(null);
                }
              },
            ),
        ],
      ),
      body: Column(
        children: [
          // Chat selector (Personal + Groups)
          Container(
            height: 56,
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                const SizedBox(width: 12),
                IconButton(
                  icon: const Icon(Icons.add_circle_outline),
                  tooltip: 'Buat grup baru',
                  onPressed: () async {
                    final nameCtrl = TextEditingController();
                    final descCtrl = TextEditingController();

                    final res = await showDialog<bool?>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: const Text('Buat Grup Baru'),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextField(
                              controller: nameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Nama grup',
                              ),
                            ),
                            TextField(
                              controller: descCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Deskripsi (opsional)',
                              ),
                            ),
                          ],
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: const Text('Batal'),
                          ),
                          ElevatedButton(
                            onPressed: () async {
                              final name = nameCtrl.text.trim();
                              if (name.isEmpty) return;

                              final id = uuid.v4();
                              final g = Group(
                                id: id,
                                name: name,
                                description: descCtrl.text.trim().isEmpty
                                    ? null
                                    : descCtrl.text.trim(),
                                icon: null,
                                createdAt: DateTime.now(),
                                createdBy: AuthService.instance.userId,
                              );

                              await DBService.instance.insertGroup(g);
                              RealtimeSyncService.instance.notifyLocalChange(
                                table: 'groups',
                                id: g.id,
                              );
                              final member = GroupMember(
                                id: 'gm_${id}_${AuthService.instance.userId}',
                                groupId: id,
                                userId: AuthService.instance.userId,
                                role: 'owner',
                                status: 'accepted',
                                joinedAt: DateTime.now(),
                              );
                              await DBService.instance.insertGroupMember(
                                member,
                              );
                              RealtimeSyncService.instance.notifyLocalChange(
                                table: 'group_members',
                                id: member.id,
                              );
                              final gs2 = await DBService.instance.getGroups();
                              groupsState.value = gs2;
                              selectedGroupId.value = id;

                              final prefs =
                                  await SharedPreferences.getInstance();
                              await prefs.setString(prefKeySelectedGroup, id);

                              final list2 = await DBService.instance
                                  .getMessagesForGroup(id);
                              messagesState.value = list2.reversed.toList();

                              await subscribeRealtime(id);

                              if (ctx.mounted) {
                                Navigator.of(ctx).pop(true);
                              }
                            },
                            child: const Text('Buat'),
                          ),
                        ],
                      ),
                    );

                    if (res == true) {
                      // Group created and selected
                    }
                  },
                ),
                IconButton(
                  icon: const Icon(Icons.input),
                  tooltip: 'Terima invite',
                  onPressed: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => const AcceptInviteScreen(),
                      ),
                    );
                    final gs2 = await DBService.instance.getGroups();
                    groupsState.value = gs2;
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Personal'),
                  selected: selectedGroupId.value == null,
                  onSelected: (_) async {
                    selectedGroupId.value = null;
                    final prefs = await SharedPreferences.getInstance();
                    await prefs.remove(prefKeySelectedGroup);

                    final list = await DBService.instance.getMessagesForGroup(
                      null,
                    );
                    messagesState.value = list.reversed.toList();

                    await subscribeRealtime(null);
                  },
                ),
                const SizedBox(width: 8),
                ...groupsState.value.map(
                  (g) => Padding(
                    padding: const EdgeInsets.only(right: 8.0),
                    child: GestureDetector(
                      onLongPress: () async {
                        final choice = await showModalBottomSheet<String?>(
                          context: context,
                          builder: (ctx) => SafeArea(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                ListTile(
                                  leading: const Icon(Icons.edit),
                                  title: const Text('Ubah nama grup'),
                                  onTap: () => Navigator.of(ctx).pop('edit'),
                                ),
                                ListTile(
                                  leading: const Icon(Icons.group),
                                  title: const Text('Kelola anggota'),
                                  onTap: () =>
                                      Navigator.of(ctx).pop('settings'),
                                ),
                                ListTile(
                                  leading: const Icon(Icons.delete_forever),
                                  title: const Text('Hapus grup'),
                                  onTap: () => Navigator.of(ctx).pop('delete'),
                                ),
                                ListTile(
                                  leading: const Icon(Icons.close),
                                  title: const Text('Tutup'),
                                  onTap: () => Navigator.of(ctx).pop(null),
                                ),
                              ],
                            ),
                          ),
                        );

                        if (!context.mounted) return;

                        if (choice == 'edit') {
                          final editNameCtrl = TextEditingController(
                            text: g.name,
                          );
                          await showDialog(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Ubah Nama Grup'),
                              content: TextField(
                                controller: editNameCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Nama baru',
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(),
                                  child: const Text('Batal'),
                                ),
                                ElevatedButton(
                                  onPressed: () async {
                                    final newName = editNameCtrl.text.trim();
                                    if (newName.isNotEmpty) {
                                      final updated = Group(
                                        id: g.id,
                                        name: newName,
                                        description: g.description,
                                        icon: g.icon,
                                        createdAt: g.createdAt,
                                        createdBy: g.createdBy,
                                      );
                                      await DBService.instance.updateGroup(
                                        updated,
                                      );
                                      final gs2 = await DBService.instance
                                          .getGroups();
                                      groupsState.value = gs2;
                                    }
                                    if (ctx.mounted) Navigator.of(ctx).pop();
                                  },
                                  child: const Text('Simpan'),
                                ),
                              ],
                            ),
                          );
                        } else if (choice == 'settings') {
                          final deleted = await Navigator.of(context)
                              .push<bool>(
                                MaterialPageRoute(
                                  builder: (_) => GroupSettingsScreen(
                                    groupId: g.id,
                                    currentUserId: AuthService.instance.userId,
                                  ),
                                ),
                              );
                          if (deleted == true) {
                            final gs2 = await DBService.instance.getGroups();
                            groupsState.value = gs2;
                            if (selectedGroupId.value == g.id) {
                              selectedGroupId.value = null;
                              final prefs =
                                  await SharedPreferences.getInstance();
                              await prefs.remove(prefKeySelectedGroup);
                              final list = await DBService.instance
                                  .getMessagesForGroup(null);
                              messagesState.value = list.reversed.toList();
                              await subscribeRealtime(null);
                            }
                          }
                        } else if (choice == 'delete') {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Hapus Grup'),
                              content: const Text(
                                'Yakin ingin menghapus grup ini?',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.of(ctx).pop(false),
                                  child: const Text('Batal'),
                                ),
                                ElevatedButton(
                                  onPressed: () => Navigator.of(ctx).pop(true),
                                  child: const Text('Hapus'),
                                ),
                              ],
                            ),
                          );

                          if (confirm == true) {
                            await DBService.instance.deleteGroup(g.id);
                            final gs2 = await DBService.instance.getGroups();
                            groupsState.value = gs2;

                            if (selectedGroupId.value == g.id) {
                              selectedGroupId.value = null;
                              final prefs =
                                  await SharedPreferences.getInstance();
                              await prefs.remove(prefKeySelectedGroup);
                              final list = await DBService.instance
                                  .getMessagesForGroup(null);
                              messagesState.value = list.reversed.toList();
                              await subscribeRealtime(null);
                            }
                          }
                        }
                      },
                      child: ChoiceChip(
                        label: Text(g.name),
                        selected: selectedGroupId.value == g.id,
                        onSelected: (_) async {
                          selectedGroupId.value = g.id;
                          final prefs = await SharedPreferences.getInstance();
                          await prefs.setString(prefKeySelectedGroup, g.id);

                          final list = await DBService.instance
                              .getMessagesForGroup(g.id);
                          messagesState.value = list.reversed.toList();

                          await subscribeRealtime(g.id);
                          await catchUpMessages();
                        },
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
            ),
          ),

          // Messages list
          Expanded(
            child: messagesState.value.isEmpty
                ? Center(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconBadge(
                            Icons.chat_bubble_outline,
                            color: Theme.of(context).colorScheme.primary,
                            size: 64,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Catat dengan mengetik',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Tulis seperti chat biasa, lalu aku catat. Coba salah satu:',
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
                              for (final example in const [
                                'makan siang 35rb',
                                'gaji bulan ini 7jt',
                                'bensin 50rb kemarin',
                                'kopi 2x 25rb',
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
                              !_isSameDay(
                                msg.createdAt,
                                messagesState.value[index + 1].createdAt,
                              ));

                      return SizeTransition(
                        sizeFactor: animation,
                        child: Column(
                          children: [
                            // Date separator
                            if (showDate)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 12,
                                ),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 6,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Text(
                                    _formatDateSeparator(msg.createdAt),
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.onSurfaceVariant,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ),

                            // Message bubble
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 3,
                              ),
                              child: Row(
                                mainAxisAlignment: isMe
                                    ? MainAxisAlignment.end
                                    : MainAxisAlignment.start,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  // Avatar for system/group messages
                                  if (!isMe &&
                                      selectedGroupId.value != null) ...[
                                    Container(
                                      width: 32,
                                      height: 32,
                                      decoration: BoxDecoration(
                                        color: Colors.blue.withValues(
                                          alpha: 0.14,
                                        ),
                                        shape: BoxShape.circle,
                                      ),
                                      child: Center(
                                        child: Icon(
                                          msg.isSystem
                                              ? Icons.smart_toy
                                              : Icons.person,
                                          size: 18,
                                          color: Colors.blue.shade700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                  ],

                                  // Message content
                                  Flexible(
                                    child: GestureDetector(
                                      onLongPress: () async {
                                        final choice =
                                            await showModalBottomSheet<String?>(
                                              context: context,
                                              builder: (ctx) => SafeArea(
                                                child: Column(
                                                  mainAxisSize:
                                                      MainAxisSize.min,
                                                  children: [
                                                    ListTile(
                                                      leading: const Icon(
                                                        Icons.delete,
                                                        color: Colors.red,
                                                      ),
                                                      title: const Text(
                                                        'Hapus Pesan',
                                                      ),
                                                      onTap: () => Navigator.of(
                                                        ctx,
                                                      ).pop('delete'),
                                                    ),
                                                    ListTile(
                                                      leading: const Icon(
                                                        Icons.close,
                                                      ),
                                                      title: const Text(
                                                        'Batal',
                                                      ),
                                                      onTap: () => Navigator.of(
                                                        ctx,
                                                      ).pop(null),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            );

                                        if (choice == 'delete' &&
                                            context.mounted) {
                                          final confirm = await showDialog<bool>(
                                            context: context,
                                            builder: (ctx) => AlertDialog(
                                              title: const Text('Hapus Pesan'),
                                              content: const Text(
                                                'Yakin ingin menghapus pesan ini dan transaksi terkait?',
                                              ),
                                              actions: [
                                                TextButton(
                                                  onPressed: () => Navigator.of(
                                                    ctx,
                                                  ).pop(false),
                                                  child: const Text('Batal'),
                                                ),
                                                ElevatedButton(
                                                  style:
                                                      ElevatedButton.styleFrom(
                                                        backgroundColor:
                                                            Colors.red,
                                                        foregroundColor:
                                                            Colors.white,
                                                      ),
                                                  onPressed: () => Navigator.of(
                                                    ctx,
                                                  ).pop(true),
                                                  child: const Text('Hapus'),
                                                ),
                                              ],
                                            ),
                                          );

                                          if (confirm == true &&
                                              context.mounted) {
                                            await DBService.instance
                                                .deleteMessage(msg.id);
                                            final idx = messagesState.value
                                                .indexWhere(
                                                  (m) => m.id == msg.id,
                                                );
                                            if (idx != -1) {
                                              messagesState
                                                  .value = messagesState.value
                                                  .where((m) => m.id != msg.id)
                                                  .toList();
                                              listKey.value.currentState
                                                  ?.removeItem(
                                                    idx,
                                                    (context, animation) =>
                                                        const SizedBox.shrink(),
                                                    duration: const Duration(
                                                      milliseconds: 300,
                                                    ),
                                                  );
                                            }

                                            if (context.mounted) {
                                              ScaffoldMessenger.of(
                                                context,
                                              ).showSnackBar(
                                                const SnackBar(
                                                  content: Text(
                                                    'Pesan berhasil dihapus',
                                                  ),
                                                ),
                                              );
                                            }
                                          }
                                        }
                                      },
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 14,
                                          vertical: 10,
                                        ),
                                        decoration: BoxDecoration(
                                          color: isMe
                                              ? Theme.of(
                                                  context,
                                                ).colorScheme.primary
                                              : Theme.of(context)
                                                    .colorScheme
                                                    .surfaceContainerHigh,
                                          borderRadius: BorderRadius.only(
                                            topLeft: const Radius.circular(16),
                                            topRight: const Radius.circular(16),
                                            bottomLeft: Radius.circular(
                                              isMe ? 16 : 4,
                                            ),
                                            bottomRight: Radius.circular(
                                              isMe ? 4 : 16,
                                            ),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            // Group sender name (if in group and not from me)
                                            if (!isMe &&
                                                selectedGroupId.value !=
                                                    null) ...[
                                              Text(
                                                msg.isSystem
                                                    ? (fromOther
                                                          ? 'Sistem · ${msg.senderName ?? 'Anggota'}'
                                                          : 'Sistem')
                                                    : (msg.senderName ??
                                                          'Anggota'),
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: Theme.of(
                                                    context,
                                                  ).colorScheme.primary,
                                                ),
                                              ),
                                              const SizedBox(height: 4),
                                            ],

                                            // Message text (saved transactions get a card;
                                            // the text is the fallback after a restart)
                                            if (richCards.value[msg.id] != null)
                                              ChatCardView(
                                                richCards.value[msg.id]!,
                                              )
                                            else if (msg.isSystem &&
                                                msg.parsedTransaction != null)
                                              _SavedCard(
                                                tx: msg.parsedTransaction!,
                                                footer: msg.text
                                                    .split('\n')
                                                    .skip(1)
                                                    .join('\n')
                                                    .trim(),
                                              )
                                            else
                                              Text(
                                                msg.text,
                                                style: TextStyle(
                                                  fontSize: 15,
                                                  color: isMe
                                                      ? Theme.of(
                                                          context,
                                                        ).colorScheme.onPrimary
                                                      : Theme.of(
                                                          context,
                                                        ).colorScheme.onSurface,
                                                  height: 1.4,
                                                ),
                                              ),

                                            const SizedBox(height: 4),

                                            // Timestamp and status
                                            Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  DateFormat(
                                                    'HH:mm',
                                                  ).format(msg.createdAt),
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: isMe
                                                        ? Theme.of(context)
                                                              .colorScheme
                                                              .onPrimary
                                                              .withValues(
                                                                alpha: 0.7,
                                                              )
                                                        : Theme.of(context)
                                                              .colorScheme
                                                              .onSurfaceVariant,
                                                  ),
                                                ),
                                                if (isMe) ...[
                                                  const SizedBox(width: 4),
                                                  Icon(
                                                    Icons.done_all,
                                                    size: 14,
                                                    color:
                                                        selectedGroupId.value !=
                                                            null
                                                        ? Theme.of(context)
                                                              .colorScheme
                                                              .onPrimary
                                                        : Theme.of(context)
                                                              .colorScheme
                                                              .onPrimary
                                                              .withValues(
                                                                alpha: 0.7,
                                                              ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),

                                  // Spacer for alignment
                                  if (!isMe && selectedGroupId.value == null)
                                    const SizedBox(width: 40),
                                  if (isMe) const SizedBox(width: 40),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),

          if (isListening.value)
            ListeningPanel(
              level: voiceLevel,
              transcript: voiceText,
              onFinish: finishVoice,
              onCancel: cancelVoice,
            ),
          QuickReplyBar(replies: quickReplies.value),

          // Input bar
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainer,
            ),
            child: Row(
              children: [
                // Voice button
                IconButton(
                  icon: Icon(isListening.value ? Icons.mic : Icons.mic_none),
                  tooltip: isListening.value ? 'Selesai bicara' : 'Input suara',
                  color: isListening.value
                      ? Theme.of(context).colorScheme.error
                      : null,
                  onPressed: () =>
                      isListening.value ? finishVoice() : startVoice(),
                ),

                // OCR button
                IconButton(
                  icon: const Icon(Icons.camera_alt),
                  onPressed: () async {
                    final choice = await showModalBottomSheet<String>(
                      context: context,
                      builder: (ctx) => SafeArea(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ListTile(
                              leading: const Icon(Icons.camera_alt),
                              title: const Text('Scan dari Kamera'),
                              onTap: () => Navigator.pop(ctx, 'camera'),
                            ),
                            ListTile(
                              leading: const Icon(Icons.photo_library),
                              title: const Text('Ambil dari Galeri'),
                              onTap: () => Navigator.pop(ctx, 'gallery'),
                            ),
                          ],
                        ),
                      ),
                    );

                    if (choice == null || !context.mounted) return;

                    try {
                      final receipt = choice == 'camera'
                          ? await OCRService.instance.scanFromCamera()
                          : await OCRService.instance.scanFromGallery();

                      if (receipt == null || !context.mounted) return;

                      double totalAmount = receipt.totalAmount;
                      if (receipt.items.isNotEmpty) {
                        final itemsTotal = receipt.items.fold<double>(
                          0,
                          (sum, item) => sum + item.price,
                        );
                        final selection = await showDialog<String>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Preview Struk'),
                            content: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text('Toko: ${receipt.merchantName}'),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Total Struk: Rp ${nf.format(receipt.totalAmount)}',
                                  ),
                                  Text(
                                    'Total Item: Rp ${nf.format(itemsTotal)}',
                                  ),
                                  const SizedBox(height: 12),
                                  const Text('Item (ringkas):'),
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
                                          '- ${it.name} (Rp ${nf.format(it.price)})',
                                        );
                                      },
                                    ),
                                  ),
                                  if (receipt.items.length > 10)
                                    Padding(
                                      padding: EdgeInsets.only(top: 6),
                                      child: Text(
                                        '...dan item lainnya',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, 'cancel'),
                                child: const Text('Batal'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, 'items'),
                                child: const Text('Pakai Total Item'),
                              ),
                              ElevatedButton(
                                onPressed: () => Navigator.pop(ctx, 'receipt'),
                                child: const Text('Pakai Total Struk'),
                              ),
                            ],
                          ),
                        );

                        if (selection == 'cancel' || selection == null) return;
                        if (selection == 'items') {
                          totalAmount = itemsTotal;
                        }
                      }

                      if (!context.mounted) return;

                      final total = totalAmount.toStringAsFixed(0);
                      final dateText = receipt.date != null
                          ? ' pada ${receipt.date}'
                          : '';
                      final ocrText =
                          'Belanja ${receipt.merchantName} Rp $total$dateText';
                      final parsed = await ParserService.instance.parseText(
                        ocrText,
                      );

                      ParsedTransaction ocrParsed;
                      if (parsed != null) {
                        ocrParsed = parsed;
                      } else {
                        ocrParsed = ParsedTransaction(
                          amount: totalAmount,
                          currency: 'IDR',
                          category: 'Belanja',
                          description: ocrText,
                          isIncome: false,
                          type: 'expense',
                        );
                      }

                      await promptConfirm(
                        ocrParsed,
                        source: 'ocr',
                        autoSave: true,
                      );
                    } catch (e) {
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('Gagal membaca struk: $e')),
                        );
                      }
                    }
                  },
                ),

                // Text input
                Expanded(
                  child: Container(
                    margin: const EdgeInsets.symmetric(horizontal: 4),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHigh,
                      borderRadius: BorderRadius.circular(24),
                    ),
                    child: TextField(
                      controller: controller,
                      scrollController: inputScrollController,
                      decoration: InputDecoration(
                        hintText: isListening.value
                            ? 'Mendengarkan…'
                            : 'Contoh: makan siang 35rb',
                        border: InputBorder.none,
                        contentPadding: EdgeInsets.symmetric(vertical: 10),
                      ),
                      maxLines: null,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (text) async {
                        final trimmed = text.trim();
                        controller.clear();
                        await sendMessage(trimmed);
                      },
                    ),
                  ),
                ),

                // Send button
                Container(
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    shape: BoxShape.circle,
                  ),
                  child: IconButton(
                    icon: const Icon(Icons.send),
                    color: Theme.of(context).colorScheme.onPrimary,
                    iconSize: 20,
                    onPressed: () async {
                      final text = controller.text.trim();
                      if (text.isEmpty) return;
                      controller.clear();
                      await sendMessage(text);
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Confirmation card for a saved transaction: what was recorded, at a glance.
class _SavedCard extends StatelessWidget {
  final TransactionModel tx;
  final String footer;

  const _SavedCard({required this.tx, required this.footer});

  String get _typeLabel {
    switch ((tx.type ?? '').replaceAll('_out', '')) {
      case 'saving':
        return tx.type!.endsWith('_out') ? 'Tarik tabungan' : 'Tabungan';
      case 'investment':
        return tx.type!.endsWith('_out') ? 'Jual investasi' : 'Investasi';
      default:
        return tx.isIncome ? 'Pemasukan' : 'Pengeluaran';
    }
  }

  String get _dateLabel {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(tx.date.year, tx.date.month, tx.date.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return 'Hari ini';
    if (diff == 1) return 'Kemarin';
    return DateFormat('d MMM yyyy', 'id').format(tx.date);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final type = (tx.type ?? '').replaceAll('_out', '');
    final color = context.finance.forType(type, isIncome: tx.isIncome);
    final isExpense = !tx.isIncome && (type == 'expense' || type.isEmpty);

    Widget chip(IconData icon, String label) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 14, color: cs.onSurfaceVariant),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: tt.labelMedium,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.check_circle, size: 18, color: color),
            const SizedBox(width: 6),
            Text(
              'Tercatat · $_typeLabel',
              style: tt.labelLarge?.copyWith(
                color: cs.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        MoneyText(
          isExpense ? -tx.amount : tx.amount,
          signed: tx.isIncome,
          color: color,
          style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            chip(
              Icons.sell_outlined,
              (tx.category?.trim().isNotEmpty ?? false)
                  ? tx.category!
                  : 'Tanpa kategori',
            ),
            chip(Icons.calendar_today_outlined, _dateLabel),
          ],
        ),
        if (footer.isNotEmpty) ...[
          const SizedBox(height: 10),
          Divider(height: 1, color: cs.outlineVariant),
          const SizedBox(height: 8),
          Text(
            footer,
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

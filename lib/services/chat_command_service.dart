import 'package:uuid/uuid.dart';

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/transaction_recorder.dart';

class ChatCommandResult {
  final bool handled;
  final String replyText;
  final List<TransactionModel> transactions;

  const ChatCommandResult({
    required this.handled,
    required this.replyText,
    this.transactions = const [],
  });
}

/// Shared module command executor for Phase 2 Chat commands (paired transfers,
/// goal deposits, gold transactions, recurring bills, and split-bills) so both
/// [ChatScreen] and [QuickReplyNotificationService] behave identically.
class ChatCommandService {
  ChatCommandService._();
  static const _uuid = Uuid();

  static Future<ChatCommandResult> executeCommand(
    Map<String, dynamic> intent, {
    String? groupId,
    required String messageId,
  }) async {
    final name = intent['intent']?.toString();
    switch (name) {
      case 'transfer':
        return _executeTransfer(intent, groupId: groupId, messageId: messageId);
      case 'gold':
        return _executeGold(intent, groupId: groupId);
      case 'recurring':
        return _executeRecurring(intent, groupId: groupId);
      case 'goal_action':
        return _executeGoalDeposit(
          intent,
          groupId: groupId,
          messageId: messageId,
        );
      case 'split_bill':
        return _executeSplitBill(
          intent,
          groupId: groupId,
          messageId: messageId,
        );
      default:
        return const ChatCommandResult(handled: false, replyText: '');
    }
  }

  static Future<List<Account>> _scopedAccounts(String? groupId) async {
    final accounts = await DBService.instance.getAccounts();
    return accounts.where((a) {
      if (groupId != null) {
        return a.scope == 'group' && a.groupId == groupId;
      }
      return a.scope == 'personal' || a.groupId == null;
    }).toList();
  }

  static Account? _matchAccount(List<Account> accounts, String query) {
    final q = query.trim().toLowerCase();
    for (final a in accounts) {
      if (a.name.toLowerCase() == q) return a;
    }
    for (final a in accounts) {
      if (a.name.toLowerCase().contains(q) ||
          q.contains(a.name.toLowerCase())) {
        return a;
      }
    }
    return null;
  }

  static Future<ChatCommandResult> _executeTransfer(
    Map<String, dynamic> intent, {
    String? groupId,
    required String messageId,
  }) async {
    final amount = (intent['amount'] as num?)?.toDouble() ?? 0;
    final fromName = intent['fromAccount']?.toString() ?? '';
    final toName = intent['toAccount']?.toString() ?? '';
    final currency =
        intent['currency']?.toString() ?? CurrencyService.instance.code;
    final date = (intent['date'] as DateTime?) ?? DateTime.now();

    final accounts = await _scopedAccounts(groupId);
    final fromAcc = _matchAccount(accounts, fromName);
    final toAcc = _matchAccount(accounts, toName);

    if (fromAcc == null || toAcc == null) {
      final missing = [
        if (fromAcc == null) fromName,
        if (toAcc == null) toName,
      ].join(', ');
      final available = accounts.isEmpty
          ? tr('(belum ada akun)', '(no accounts yet)')
          : accounts.map((a) => a.name).join(', ');
      return ChatCommandResult(
        handled: true,
        replyText: tr(
          '🏦 Akun tidak ditemukan ($missing). Akun tersedia: $available.',
          '🏦 Account not found ($missing). Available: $available.',
        ),
      );
    }

    if (fromAcc.id == toAcc.id) {
      return ChatCommandResult(
        handled: true,
        replyText: tr(
          '⚠️ Akun asal dan tujuan sama (${fromAcc.name}). Pilih dua akun berbeda.',
          '⚠️ Source and destination are the same (${fromAcc.name}). Pick two different accounts.',
        ),
      );
    }

    final now = DateTime.now();
    final scope = groupId == null ? 'personal' : 'group';

    final transferOut = TransactionModel(
      id: _uuid.v4(),
      messageId: messageId,
      amount: amount,
      currency: currency,
      category: 'Transfer',
      description: '${tr('Transfer ke', 'Transfer to')} ${toAcc.name}',
      date: date,
      createdAt: now,
      isIncome: false,
      type: 'transfer_out',
      accountId: fromAcc.id,
      scope: scope,
      groupId: groupId,
    );
    final transferIn = TransactionModel(
      id: _uuid.v4(),
      messageId: messageId,
      amount: amount,
      currency: currency,
      category: 'Transfer',
      description: '${tr('Transfer dari', 'Transfer from')} ${fromAcc.name}',
      date: date,
      createdAt: now,
      isIncome: true,
      type: 'transfer_in',
      accountId: toAcc.id,
      scope: scope,
      groupId: groupId,
    );

    await TransactionRecorder.record(transferOut);
    await TransactionRecorder.record(transferIn);

    final updatedFrom = await DBService.instance.getAccount(fromAcc.id);
    final updatedTo = await DBService.instance.getAccount(toAcc.id);

    return ChatCommandResult(
      handled: true,
      transactions: [transferOut, transferIn],
      replyText: tr(
        '✓ Transfer ${formatCurrency(amount, currencyCode: currency)} berhasil\n'
            '  • ${fromAcc.name} → ${toAcc.name}\n'
            '  • Saldo ${fromAcc.name}: ${formatCurrency(updatedFrom?.balance ?? fromAcc.balance - amount)} · ${toAcc.name}: ${formatCurrency(updatedTo?.balance ?? toAcc.balance + amount)}',
        '✓ Transferred ${formatCurrency(amount, currencyCode: currency)}\n'
            '  • ${fromAcc.name} → ${toAcc.name}\n'
            '  • ${fromAcc.name}: ${formatCurrency(updatedFrom?.balance ?? fromAcc.balance - amount)} · ${toAcc.name}: ${formatCurrency(updatedTo?.balance ?? toAcc.balance + amount)}',
      ),
    );
  }

  static Future<ChatCommandResult> _executeGold(
    Map<String, dynamic> intent, {
    String? groupId,
  }) async {
    final txType = intent['txType']?.toString() == 'sell' ? 'sell' : 'buy';
    final grams = (intent['grams'] as num?)?.toDouble() ?? 0;
    final brandHint = intent['brand']?.toString().toLowerCase();
    final date = (intent['date'] as DateTime?) ?? DateTime.now();

    final types = await DBService.instance.getGoldTypes(groupId: groupId);
    GoldType? selectedType;
    if (brandHint != null) {
      selectedType = types
          .where((t) => t.name.toLowerCase().contains(brandHint))
          .firstOrNull;
    }
    selectedType ??= types.firstOrNull;

    if (selectedType == null) {
      final brandName = brandHint != null
          ? brandHint[0].toUpperCase() + brandHint.substring(1)
          : 'Antam';
      final rawTotal = (intent['totalValue'] as num?)?.toDouble() ?? 0;
      final estPrice = rawTotal > 0 && grams > 0 ? rawTotal / grams : 1500000.0;
      selectedType = GoldType(
        id: 'gt_${_uuid.v4()}',
        name: brandName,
        pricePerGram: estPrice,
        currency: CurrencyService.instance.code,
        createdAt: DateTime.now(),
        scope: groupId == null ? 'personal' : 'group',
        groupId: groupId,
      );
      await DBService.instance.insertGoldType(selectedType);
    }

    final givenTotal = (intent['totalValue'] as num?)?.toDouble();
    final totalValue = (givenTotal != null && givenTotal > 0)
        ? givenTotal
        : (grams * selectedType.pricePerGram);
    final pricePerGram = grams > 0
        ? totalValue / grams
        : selectedType.pricePerGram;

    final now = DateTime.now();
    final gtx = GoldTransaction(
      id: _uuid.v4(),
      typeId: selectedType.id,
      txType: txType,
      mode: 'physical',
      grams: grams,
      pricePerGram: pricePerGram,
      totalValue: totalValue,
      date: date,
      createdAt: now,
      note: tr('Dicatat lewat Chat', 'Recorded via Chat'),
      scope: groupId == null ? 'personal' : 'group',
      groupId: groupId,
      userId: AuthService.instance.userId,
    );
    await DBService.instance.insertGoldTransaction(gtx);

    final actionLabel = txType == 'sell'
        ? tr('Jual emas', 'Sold gold')
        : tr('Beli emas', 'Bought gold');

    return ChatCommandResult(
      handled: true,
      replyText: tr(
        '🥇 $actionLabel ${grams.toStringAsFixed(grams.truncateToDouble() == grams ? 0 : 2)}g (${selectedType.name})\n'
            '  • Total: ${formatCurrency(totalValue, currencyCode: selectedType.currency)} (${formatCurrency(pricePerGram)}/g)',
        '🥇 $actionLabel ${grams.toStringAsFixed(grams.truncateToDouble() == grams ? 0 : 2)}g (${selectedType.name})\n'
            '  • Total: ${formatCurrency(totalValue, currencyCode: selectedType.currency)} (${formatCurrency(pricePerGram)}/g)',
      ),
    );
  }

  static Future<ChatCommandResult> _executeRecurring(
    Map<String, dynamic> intent, {
    String? groupId,
  }) async {
    final title =
        intent['title']?.toString() ?? tr('Tagihan Rutin', 'Recurring');
    final amount = (intent['amount'] as num?)?.toDouble() ?? 0;
    final txType = intent['txType']?.toString() == 'income'
        ? 'income'
        : 'expense';
    final frequency = intent['frequency']?.toString() ?? 'monthly';
    final nextDue = (intent['nextDueDate'] as DateTime?) ?? DateTime.now();

    final parsed = await ParserService.instance.parseText(
      '$title ${amount.toStringAsFixed(0)}',
      groupId: groupId,
    );
    final category =
        parsed?.category ?? (txType == 'income' ? 'Gaji' : 'Tagihan');
    final now = DateTime.now();

    final rule = RecurringRule(
      id: _uuid.v4(),
      title: title,
      amount: amount,
      type: txType,
      category: category,
      frequency: frequency,
      nextDueDate: nextDue,
      isActive: true,
      autoCreate: false,
      scope: groupId == null ? 'personal' : 'group',
      groupId: groupId,
      userId: AuthService.instance.userId,
      createdAt: now,
      updatedAt: now,
    );
    await DBService.instance.upsertRecurringRule(rule);

    final freqLabel = switch (frequency) {
      'weekly' => tr('Mingguan', 'Weekly'),
      'yearly' => tr('Tahunan', 'Yearly'),
      _ => tr('Bulanan', 'Monthly'),
    };

    return ChatCommandResult(
      handled: true,
      replyText: tr(
        '🔁 Pengingat rutin dibuat: $title · ${formatCurrency(amount)}\n'
            '  • Jadwal: $freqLabel · Jatuh tempo berikutnya ${formatLocalizedDate(nextDue, 'd MMM yyyy')}',
        '🔁 Recurring rule saved: $title · ${formatCurrency(amount)}\n'
            '  • Schedule: $freqLabel · Next due ${formatLocalizedDate(nextDue, 'd MMM yyyy')}',
      ),
    );
  }

  static Future<ChatCommandResult> _executeGoalDeposit(
    Map<String, dynamic> intent, {
    String? groupId,
    required String messageId,
  }) async {
    final goalQuery = intent['goalName']?.toString().trim().toLowerCase() ?? '';
    final amount = (intent['amount'] as num?)?.toDouble() ?? 0;
    final currency =
        intent['currency']?.toString() ?? CurrencyService.instance.code;
    final date = (intent['date'] as DateTime?) ?? DateTime.now();

    final goals = await DBService.instance.getGoals(
      activeOnly: true,
      groupId: groupId,
      scope: groupId == null ? 'personal' : null,
    );
    final matched = goals
        .where(
          (g) =>
              g.name.toLowerCase().contains(goalQuery) ||
              goalQuery.contains(g.name.toLowerCase()),
        )
        .firstOrNull;

    if (matched == null) {
      final avail = goals.isEmpty
          ? tr('(belum ada target aktif)', '(no active goals yet)')
          : goals.map((g) => g.name).join(', ');
      return ChatCommandResult(
        handled: true,
        replyText: tr(
          '🎯 Target "$goalQuery" belum ditemukan. Target aktif: $avail.',
          '🎯 Goal "$goalQuery" not found. Active goals: $avail.',
        ),
      );
    }

    final now = DateTime.now();
    final tx = TransactionModel(
      id: _uuid.v4(),
      messageId: messageId,
      amount: amount,
      currency: currency,
      category: 'Tabungan Target',
      description: '${tr('Setor target', 'Goal deposit')}: ${matched.name}',
      date: date,
      createdAt: now,
      isIncome: true,
      type: 'income',
      goalId: matched.id,
      accountId: matched.accountId,
      scope: groupId == null ? 'personal' : 'group',
      groupId: groupId,
    );
    await TransactionRecorder.record(tx);

    final updated = await DBService.instance.getGoal(matched.id);
    final pct = (updated ?? matched).progressPercentage.toStringAsFixed(0);
    final rem =
        ((updated ?? matched).targetAmount - (updated ?? matched).currentAmount)
            .clamp(0.0, double.infinity);

    return ChatCommandResult(
      handled: true,
      transactions: [tx],
      replyText: tr(
        '🎯 Setor ${formatCurrency(amount, currencyCode: currency)} ke "${matched.name}" berhasil!\n'
            '  • Progress: $pct% (${formatCurrency((updated ?? matched).currentAmount)} / ${formatCurrency((updated ?? matched).targetAmount)}) · kurang ${formatCurrency(rem)}',
        '🎯 Added ${formatCurrency(amount, currencyCode: currency)} to "${matched.name}"!\n'
            '  • Progress: $pct% (${formatCurrency((updated ?? matched).currentAmount)} / ${formatCurrency((updated ?? matched).targetAmount)}) · ${formatCurrency(rem)} left',
      ),
    );
  }

  static Future<ChatCommandResult> _executeSplitBill(
    Map<String, dynamic> intent, {
    String? groupId,
    required String messageId,
  }) async {
    final total = (intent['totalAmount'] as num?)?.toDouble() ?? 0;
    final peopleCount = (intent['peopleCount'] as int?) ?? 2;
    final share =
        (intent['shareAmount'] as num?)?.toDouble() ?? (total / peopleCount);
    final currency =
        intent['currency']?.toString() ?? CurrencyService.instance.code;
    final date = (intent['date'] as DateTime?) ?? DateTime.now();
    final raw = intent['raw']?.toString() ?? '';

    final parsed = await ParserService.instance.parseText(
      raw,
      groupId: groupId,
    );
    final category = parsed?.category ?? 'Eating Out';
    final now = DateTime.now();

    final tx = TransactionModel(
      id: _uuid.v4(),
      messageId: messageId,
      amount: share,
      currency: currency,
      category: category,
      description:
          '${tr('Patungan ($peopleCount org)', 'Split ($peopleCount ways)')}: $raw',
      date: date,
      createdAt: now,
      isIncome: false,
      type: 'expense',
      accountId: parsed?.accountId,
      scope: groupId == null ? 'personal' : 'group',
      groupId: groupId,
    );
    await TransactionRecorder.record(tx);

    return ChatCommandResult(
      handled: true,
      transactions: [tx],
      replyText: tr(
        '🧾 Patungan dicatat ($peopleCount orang)\n'
            '  • Total tagihan: ${formatCurrency(total, currencyCode: currency)}\n'
            '  • Porsi kamu: ${formatCurrency(share, currencyCode: currency)} · $category',
        '🧾 Split bill saved ($peopleCount ways)\n'
            '  • Bill total: ${formatCurrency(total, currencyCode: currency)}\n'
            '  • Your share: ${formatCurrency(share, currencyCode: currency)} · $category',
      ),
    );
  }
}

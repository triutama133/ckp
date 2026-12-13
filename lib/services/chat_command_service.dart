import 'package:uuid/uuid.dart';

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/chat_text.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/fx_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/goal_deposit.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/recurring_rules.dart';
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
      case 'balance_sync':
        return _executeBalanceSync(
          intent,
          groupId: groupId,
          messageId: messageId,
        );
      case 'iou_create':
      case 'compound_expense_iou':
      case 'iou_settle':
      case 'installment_create':
      case 'installment_pay':
        return _executePersonalOnly(
          name!,
          intent,
          groupId: groupId,
          messageId: messageId,
        );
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
      case 'budget_set':
        return _executeBudgetSet(intent, groupId: groupId);
      case 'fx_rate':
        return _executeFxRate(intent);
      case 'fx_refresh':
        return _executeFxRefresh();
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

  /// "kurs usd 16500" sets the rate, "kurs usd" says what it is now.
  static Future<ChatCommandResult> _executeFxRate(
    Map<String, dynamic> intent,
  ) async {
    final code = intent['code'] as String;
    final main = CurrencyService.instance.code;
    final fx = FxService.instance;
    final perUnit = (intent['perUnit'] as num?)?.toDouble();
    if (perUnit != null) {
      final ok = await fx.setRate(code, perUnit, main);
      if (!ok) {
        return ChatCommandResult(
          handled: true,
          replyText: tr(
            'Kurs itu tidak bisa dipakai. Coba: "kurs $code 16500".',
            'That rate cannot be used. Try: "rate $code 16500".',
          ),
        );
      }
    }
    final conv = fx.convert(1, code, main);
    if (conv == null) {
      return ChatCommandResult(
        handled: true,
        replyText: tr('Kurs $code belum diketahui.', 'No rate for $code yet.'),
      );
    }
    final source = switch (fx.sourceOf(code)) {
      FxSource.manual => tr('kamu yang atur', 'set by you'),
      FxSource.refreshed => tr('dari internet', 'from the internet'),
      FxSource.builtIn => tr('perkiraan awal', 'rough starting guess'),
    };
    final head = perUnit != null
        ? tr('✓ Kurs diubah', '✓ Rate changed')
        : tr('Kurs sekarang', 'Current rate');
    return ChatCommandResult(
      handled: true,
      replyText:
          '💱 $head: ${fxRateText(conv)} ($source)\n${tr('Dipakai untuk catatan berikutnya. Catatan lama tidak berubah.', 'Used for the next entries. Old entries do not change.')}',
    );
  }

  /// "perbarui kurs": fetches today's rates from the internet.
  static Future<ChatCommandResult> _executeFxRefresh() async {
    final r = await FxService.instance.refresh();
    if (r == FxRefresh.failed) {
      return ChatCommandResult(
        handled: true,
        replyText: tr(
          'Kurs belum bisa diperbarui (tidak ada koneksi). Kurs yang ada tetap dipakai.',
          'Could not refresh the rates (no connection). The current rates stay.',
        ),
      );
    }
    final main = CurrencyService.instance.code;
    final lines = <String>[
      for (final c in CurrencySpec.supported)
        if (c.code != main)
          if (FxService.instance.convert(1, c.code, main) case final conv?)
            fxRateText(conv),
    ];
    return ChatCommandResult(
      handled: true,
      replyText:
          '💱 ${tr('Kurs diperbarui', 'Rates refreshed')}:\n${lines.join('\n')}',
    );
  }

  /// "anggaran makan 1jt": sets (or changes) the monthly limit of a category.
  /// The reply names the old limit so a wrong guess is easy to put back.
  static Future<ChatCommandResult> _executeBudgetSet(
    Map<String, dynamic> intent, {
    String? groupId,
  }) async {
    final limit = (intent['limit'] as num?)?.toDouble() ?? 0;
    final category = intent['category']?.toString();
    final said = intent['categoryText']?.toString() ?? '';
    if (category == null || category.isEmpty || limit <= 0) {
      return ChatCommandResult(
        handled: true,
        replyText: tr(
          '🤔 Anggaran untuk "$said" belum kukenali. Coba sebut kategorinya, mis. "anggaran makan 1jt per bulan".',
          '🤔 I don\'t know the budget category "$said". Try e.g. "budget food 1m a month".',
        ),
      );
    }
    final existing = await DBService.instance.getBudgetForCategory(
      category,
      groupId: groupId,
    );
    final now = DateTime.now();
    await DBService.instance.upsertBudget(
      Budget(
        id: existing?.id ?? _uuid.v4(),
        category: existing?.category ?? category,
        limitAmount: limit,
        period: 'monthly',
        alertThreshold: existing?.alertThreshold ?? 0.8,
        scope: groupId == null ? 'personal' : 'group',
        groupId: groupId,
        userId: existing?.userId,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
        version: (existing?.version ?? 0) + 1,
      ),
    );
    final newText = formatCurrency(limit);
    final oldLine = existing == null
        ? ''
        : tr(
            '\nSebelumnya ${formatCurrency(existing.limitAmount)}. Ketik "anggaran $said ${formatCurrency(existing.limitAmount)}" untuk mengembalikan.',
            '\nWas ${formatCurrency(existing.limitAmount)}. Type "budget $said ${formatCurrency(existing.limitAmount)}" to put it back.',
          );
    return ChatCommandResult(
      handled: true,
      replyText: tr(
        '✅ Anggaran $category: $newText per bulan.$oldLine',
        '✅ Budget for $category: $newText a month.$oldLine',
      ),
    );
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

    final transferId = _uuid.v4(); // links the two halves
    final transferOut = TransactionModel(
      transferId: transferId,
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
      transferId: transferId,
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

    // The money comes out of an account: the one named in the sentence
    // ("nabung target liburan 500rb dari bca"), else the only account, else
    // the one with the most money. Without any account it stays plain income.
    final sources = GoalDeposit.sourceAccountsFor(
      matched,
      await DBService.instance.getAccounts(),
    );
    final raw = intent['raw']?.toString().toLowerCase() ?? '';
    Account? source = sources
        .where(
          (a) => RegExp(
            r'(?<![a-z0-9])' +
                RegExp.escape(a.name.toLowerCase()) +
                r'(?![a-z0-9])',
          ).hasMatch(raw),
        )
        .firstOrNull;
    if (source == null && sources.isNotEmpty) {
      final byBalance = [...sources]
        ..sort((a, b) => b.balance.compareTo(a.balance));
      source = byBalance.first;
    }

    final List<TransactionModel> saved;
    if (source != null) {
      saved = await GoalDeposit.record(
        matched,
        [DepositPart(source, amount)],
        when: date,
        messageId: messageId,
      );
    } else {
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
      saved = [tx];
    }
    final fromNote = source == null
        ? ''
        : tr(' dari ${source.name}', ' from ${source.name}');

    final updated = await DBService.instance.getGoal(matched.id);
    final pct = (updated ?? matched).progressPercentage.toStringAsFixed(0);
    final rem =
        ((updated ?? matched).targetAmount - (updated ?? matched).currentAmount)
            .clamp(0.0, double.infinity);

    return ChatCommandResult(
      handled: true,
      transactions: saved,
      replyText: tr(
        '🎯 Setor ${formatCurrency(amount, currencyCode: currency)} ke "${matched.name}"$fromNote berhasil!\n'
            '  • Progress: $pct% (${formatCurrency((updated ?? matched).currentAmount)} / ${formatCurrency((updated ?? matched).targetAmount)}) · kurang ${formatCurrency(rem)}',
        '🎯 Added ${formatCurrency(amount, currencyCode: currency)} to "${matched.name}"$fromNote!\n'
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

  static Future<ChatCommandResult> _executeBalanceSync(
    Map<String, dynamic> intent, {
    String? groupId,
    required String messageId,
  }) async {
    final accountName = intent['accountName']?.toString() ?? '';
    final targetBalance = (intent['targetBalance'] as num?)?.toDouble() ?? 0;
    final currency =
        intent['currency']?.toString() ?? CurrencyService.instance.code;
    final date = (intent['date'] as DateTime?) ?? DateTime.now();

    final accounts = await _scopedAccounts(groupId);
    final acc = _matchAccount(accounts, accountName);
    if (acc == null) {
      final available = accounts.isEmpty
          ? tr('(belum ada akun)', '(no accounts yet)')
          : accounts.map((a) => a.name).join(', ');
      return ChatCommandResult(
        handled: true,
        replyText: tr(
          '🏦 Akun "$accountName" tidak ditemukan. Akun tersedia: $available.',
          '🏦 Account "$accountName" not found. Available: $available.',
        ),
      );
    }

    final diff = targetBalance - acc.balance;
    if (diff.abs() < 0.01) {
      return ChatCommandResult(
        handled: true,
        replyText: tr(
          '✅ Saldo ${acc.name} sudah sesuai di ${formatCurrency(targetBalance, currencyCode: currency)}.',
          '✅ ${acc.name} balance is already at ${formatCurrency(targetBalance, currencyCode: currency)}.',
        ),
      );
    }

    final isUp = diff > 0;
    final tx = TransactionModel(
      id: _uuid.v4(),
      messageId: messageId,
      amount: diff.abs(),
      currency: currency,
      category: tr('Penyesuaian Saldo', 'Balance Sync'),
      description: tr(
        'Koreksi saldo ${acc.name} → ${formatCurrency(targetBalance, currencyCode: currency)}',
        'Balance sync ${acc.name} → ${formatCurrency(targetBalance, currencyCode: currency)}',
      ),
      date: date,
      createdAt: DateTime.now(),
      isIncome: isUp,
      type: isUp ? 'adjustment_in' : 'adjustment_out',
      accountId: acc.id,
      scope: groupId == null ? 'personal' : 'group',
      groupId: groupId,
    );
    await TransactionRecorder.record(tx);

    final signedDiff =
        '${isUp ? '+' : '-'}${formatCurrency(diff.abs(), currencyCode: currency)}';
    return ChatCommandResult(
      handled: true,
      transactions: [tx],
      replyText: tr(
        '⚖️ Saldo ${acc.name} disesuaikan!\n'
            '  • ${formatCurrency(acc.balance, currencyCode: currency)} → ${formatCurrency(targetBalance, currencyCode: currency)} ($signedDiff · tidak mengubah total pemasukan/pengeluaran).',
        '⚖️ ${acc.name} balance updated!\n'
            '  • ${formatCurrency(acc.balance, currencyCode: currency)} → ${formatCurrency(targetBalance, currencyCode: currency)} ($signedDiff · does not inflate income/expense).',
      ),
    );
  }

  /// Installments and IOUs are not synced to groups (they live on this phone
  /// only), so in a group space they are kept in the Personal space and the
  /// reply says so, instead of being saved as group items nobody else sees.
  static Future<ChatCommandResult> _executePersonalOnly(
    String name,
    Map<String, dynamic> intent, {
    required String? groupId,
    required String messageId,
  }) async {
    var scopeGroup = groupId;
    if (groupId != null) {
      // Older group-scoped rows (made before this rule) are still found.
      if (name == 'iou_settle') {
        final person = intent['person']?.toString().trim() ?? '';
        final legacy = await DBService.instance.findOpenIousByPerson(
          person,
          groupId: groupId,
        );
        if (legacy.isEmpty) scopeGroup = null;
      } else if (name == 'installment_pay') {
        final target = intent['target']?.toString().trim() ?? '';
        final legacy = await DBService.instance.findActiveInstallmentsByTitle(
          target,
          groupId: groupId,
        );
        if (legacy.isEmpty) scopeGroup = null;
      } else {
        scopeGroup = null;
      }
    }
    final result = switch (name) {
      'iou_create' => await _executeIouCreate(
        intent,
        groupId: scopeGroup,
        messageId: messageId,
      ),
      'compound_expense_iou' => await _executeCompoundExpenseIou(
        intent,
        groupId: scopeGroup,
        messageId: messageId,
      ),
      'iou_settle' => await _executeIouSettle(
        intent,
        groupId: scopeGroup,
        messageId: messageId,
      ),
      'installment_create' => await _executeInstallmentCreate(
        intent,
        groupId: scopeGroup,
        messageId: messageId,
      ),
      _ => await _executeInstallmentPay(
        intent,
        groupId: scopeGroup,
        messageId: messageId,
      ),
    };
    if (groupId == null || scopeGroup != null || !result.handled) return result;
    return ChatCommandResult(
      handled: result.handled,
      transactions: result.transactions,
      replyText:
          '${result.replyText}\n'
          '${tr('🔒 Dicatat di ruang Pribadi: cicilan & piutang tidak dibagikan ke grup.', '🔒 Saved in your Personal space: installments and IOUs are not shared with the group.')}',
    );
  }

  static Future<ChatCommandResult> _executeIouCreate(
    Map<String, dynamic> intent, {
    String? groupId,
    required String messageId,
  }) async {
    final direction = intent['direction']?.toString() ?? 'receivable';
    final person = intent['person']?.toString().trim() ?? tr('Teman', 'Friend');
    final amount = (intent['amount'] as num?)?.toDouble() ?? 0;
    final currency =
        intent['currency']?.toString() ?? CurrencyService.instance.code;
    final date = (intent['date'] as DateTime?) ?? DateTime.now();
    final raw = intent['raw']?.toString() ?? '';

    final parsed = await ParserService.instance.parseText(
      raw,
      groupId: groupId,
    );
    final accounts = await _scopedAccounts(groupId);
    final resolvedAccountId =
        parsed?.accountId ?? (accounts.length == 1 ? accounts.first.id : null);

    final isRecv = direction == 'receivable';
    final txId = _uuid.v4();
    final now = DateTime.now();
    final scope = groupId == null ? 'personal' : 'group';

    final tx = TransactionModel(
      id: txId,
      messageId: messageId,
      amount: amount,
      currency: currency,
      category: isRecv
          ? tr('Talangan / Piutang', 'Receivable / Reimburse')
          : tr('Hutang', 'Payable / Loan'),
      // Short and readable in History; what the person typed stays in the
      // IOU's own note.
      description: isRecv
          ? '${tr('Talangan untuk', 'Fronted for')} $person'
          : '${tr('Pinjam dari', 'Borrowed from')} $person',
      date: date,
      createdAt: now,
      isIncome: !isRecv,
      type: isRecv ? 'receivable_out' : 'debt_in',
      accountId: resolvedAccountId,
      scope: scope,
      groupId: groupId,
    );
    await TransactionRecorder.record(tx);

    final entry = IouEntry(
      id: 'iou_${_uuid.v4()}',
      direction: direction,
      person: person,
      amount: amount,
      currency: currency,
      note: raw,
      accountId: resolvedAccountId,
      txId: txId,
      scope: scope,
      groupId: groupId,
      createdAt: now,
    );
    await DBService.instance.insertIou(entry);

    final accLabel = resolvedAccountId != null
        ? accounts
              .where((a) => a.id == resolvedAccountId)
              .map((a) => a.name)
              .firstOrNull
        : null;
    final accSuffix = accLabel != null ? ' ($accLabel)' : '';
    return ChatCommandResult(
      handled: true,
      transactions: [tx],
      replyText: isRecv
          ? tr(
              '🤝 Piutang / talangan dicatat$accSuffix!\n'
                  '  • $person: ${formatCurrency(amount, currencyCode: currency)}\n'
                  '  • Saldo akun diperbarui tanpa membebani budget pengeluaranmu. Ketik "$person udah bayar" saat lunas.',
              '🤝 Receivable logged$accSuffix!\n'
                  '  • $person: ${formatCurrency(amount, currencyCode: currency)}\n'
                  '  • Account balance updated without distorting your budgets. Type "$person paid back" when settled.',
            )
          : tr(
              '🧾 Hutang dicatat$accSuffix!\n'
                  '  • Dari $person: ${formatCurrency(amount, currencyCode: currency)}\n'
                  '  • Saldo bertambah. Ketik "bayar hutang ke $person" saat melunasi.',
              '🧾 Payable logged$accSuffix!\n'
                  '  • From $person: ${formatCurrency(amount, currencyCode: currency)}\n'
                  '  • Balance updated. Type "pay $person back" when settled.',
            ),
    );
  }

  /// Handles compound sentences such as
  /// `"servis motor 450rb tapi 150rb ditalangin Andi"` or
  /// `"makan 120rb tapi 40rb talangin Budi"`: records the net expense cleanly
  /// alongside the receivable or payable IOU without double-counting cash.
  static Future<ChatCommandResult> _executeCompoundExpenseIou(
    Map<String, dynamic> intent, {
    String? groupId,
    required String messageId,
  }) async {
    final totalAmount = (intent['totalAmount'] as num?)?.toDouble() ?? 0;
    final iouAmount = (intent['iouAmount'] as num?)?.toDouble() ?? 0;
    final direction = intent['direction']?.toString() ?? 'receivable';
    final person = intent['person']?.toString().trim() ?? tr('Teman', 'Friend');
    final expenseClause = intent['expenseClause']?.toString() ?? '';
    final raw = intent['raw']?.toString() ?? '';
    final date = (intent['date'] as DateTime?) ?? DateTime.now();

    final parsed = await ParserService.instance.parseText(
      expenseClause.isNotEmpty ? expenseClause : raw,
      groupId: groupId,
    );
    final currency =
        parsed?.currency ??
        intent['currency']?.toString() ??
        CurrencyService.instance.code;
    final accounts = await _scopedAccounts(groupId);
    final resolvedAccountId =
        parsed?.accountId ?? (accounts.length == 1 ? accounts.first.id : null);
    final now = DateTime.now();
    final scope = groupId == null ? 'personal' : 'group';
    final isRecv = direction == 'receivable';
    final outOfPocket = (totalAmount - iouAmount).clamp(0.0, totalAmount);

    final createdTxs = <TransactionModel>[];
    // Fronted for a friend: only my own part is my spending, the rest is money
    // owed to me. A friend covered part of my bill: the whole bill was my
    // spending, and their part is money I borrowed (so the account only loses
    // what I paid myself, and the debt repayment later is not spending again).
    final myExpense = isRecv ? outOfPocket : totalAmount;
    if (myExpense > 0) {
      final expenseTx = TransactionModel(
        id: _uuid.v4(),
        messageId: messageId,
        amount: myExpense,
        currency: currency,
        category: parsed?.category ?? 'Other',
        description: parsed?.description ?? expenseClause,
        date: date,
        createdAt: now,
        isIncome: false,
        type: 'expense',
        accountId: resolvedAccountId,
        scope: scope,
        groupId: groupId,
      );
      await TransactionRecorder.record(expenseTx);
      createdTxs.add(expenseTx);
    }

    String? iouTxId;
    if (iouAmount > 0) {
      iouTxId = _uuid.v4();
      final iouTx = TransactionModel(
        id: iouTxId,
        messageId: messageId,
        amount: iouAmount,
        currency: currency,
        category: isRecv
            ? tr('Talangan / Piutang', 'Receivable / Reimburse')
            : tr('Hutang', 'Payable / Loan'),
        description: isRecv
            ? '${tr('Talangan untuk', 'Fronted for')} $person'
            : '${tr('Dibayarin', 'Covered by')} $person',
        date: date,
        createdAt: now,
        isIncome: !isRecv,
        type: isRecv ? 'receivable_out' : 'debt_in',
        accountId: resolvedAccountId,
        scope: scope,
        groupId: groupId,
      );
      await TransactionRecorder.record(iouTx);
      createdTxs.add(iouTx);
    }

    await DBService.instance.insertIou(
      IouEntry(
        id: 'iou_${_uuid.v4()}',
        direction: direction,
        person: person,
        amount: iouAmount,
        currency: currency,
        note: raw,
        accountId: resolvedAccountId,
        txId: iouTxId,
        scope: scope,
        groupId: groupId,
        createdAt: now,
      ),
    );

    final desc = (parsed?.description ?? expenseClause).trim();
    final reply = isRecv
        ? tr(
            '✓ Tercatat ($desc):\n'
                '  • Beban pribadimu: ${formatCurrency(outOfPocket, currencyCode: currency)}\n'
                '  • Piutang / talangan $person: ${formatCurrency(iouAmount, currencyCode: currency)}\n'
                'Ketik "$person udah bayar" saat diganti.',
            '✓ Logged ($desc):\n'
                '  • Your net expense: ${formatCurrency(outOfPocket, currencyCode: currency)}\n'
                '  • Receivable from $person: ${formatCurrency(iouAmount, currencyCode: currency)}\n'
                'Type "$person paid back" when settled.',
          )
        : tr(
            '✓ Tercatat ($desc):\n'
                '  • Total pengeluaran: ${formatCurrency(totalAmount, currencyCode: currency)}\n'
                '  • Dibayar langsung: ${formatCurrency(outOfPocket, currencyCode: currency)}\n'
                '  • Hutang ke $person: ${formatCurrency(iouAmount, currencyCode: currency)}\n'
                'Ketik "bayar hutang ke $person" saat melunasi.',
            '✓ Logged ($desc):\n'
                '  • Total expense: ${formatCurrency(totalAmount, currencyCode: currency)}\n'
                '  • Paid out of pocket: ${formatCurrency(outOfPocket, currencyCode: currency)}\n'
                '  • Payable to $person: ${formatCurrency(iouAmount, currencyCode: currency)}\n'
                'Type "pay $person back" when settled.',
          );

    return ChatCommandResult(
      handled: true,
      transactions: createdTxs,
      replyText: reply,
    );
  }

  static Future<ChatCommandResult> _executeIouSettle(
    Map<String, dynamic> intent, {
    String? groupId,
    required String messageId,
  }) async {
    final person = intent['person']?.toString().trim() ?? '';
    final matches = await DBService.instance.findOpenIousByPerson(
      person,
      groupId: groupId,
    );
    if (matches.isEmpty) {
      return ChatCommandResult(
        handled: true,
        replyText: tr(
          '🔍 Tidak ada piutang/hutang aktif atas nama "$person". Ketik "cek piutang" untuk melihat daftarnya.',
          '🔍 No open receivables/payables matching "$person". Type "check ious" to inspect.',
        ),
      );
    }

    final target = matches.first;
    final tx = await settleIouEntry(target, messageId: messageId);
    return ChatCommandResult(
      handled: true,
      transactions: [tx],
      replyText: target.isReceivable
          ? tr(
              '✅ Piutang dari ${target.person} lunas! ${formatCurrency(target.remainingAmount, currencyCode: target.currency)} dikembalikan ke saldo.',
              '✅ ${target.person} settled! ${formatCurrency(target.remainingAmount, currencyCode: target.currency)} credited back to your balance.',
            )
          : tr(
              '✅ Hutang ke ${target.person} lunas! ${formatCurrency(target.remainingAmount, currencyCode: target.currency)} dipotong dari saldo.',
              '✅ Paid back ${target.person}! ${formatCurrency(target.remainingAmount, currencyCode: target.currency)} deducted from balance.',
            ),
    );
  }

  /// Shared helper used by both Chat commands and 1-tap UI settle buttons.
  static Future<TransactionModel> settleIouEntry(
    IouEntry entry, {
    String? accountId,
    String? messageId,
  }) async {
    final remaining = entry.remainingAmount;
    final resolvedAcc = accountId ?? entry.accountId;
    final isRecv = entry.isReceivable;
    final now = DateTime.now();

    final tx = TransactionModel(
      id: _uuid.v4(),
      messageId: messageId,
      amount: remaining,
      currency: entry.currency,
      category: isRecv
          ? tr('Pelunasan Piutang', 'Receivable Settled')
          : tr('Pelunasan Hutang', 'Debt Settled'),
      description: isRecv
          ? '${tr('Pelunasan dari', 'Settled by')} ${entry.person}'
          : '${tr('Bayar hutang ke', 'Paid back')} ${entry.person}',
      date: now,
      createdAt: now,
      isIncome: isRecv,
      type: isRecv ? 'receivable_in' : 'debt_out',
      accountId: resolvedAcc,
      scope: entry.scope,
      groupId: entry.groupId,
    );
    await TransactionRecorder.record(tx);
    await DBService.instance.markIouSettled(entry.id);
    return tx;
  }

  static Future<ChatCommandResult> _executeInstallmentCreate(
    Map<String, dynamic> intent, {
    String? groupId,
    required String messageId,
  }) async {
    final title =
        intent['title']?.toString().trim() ?? tr('Cicilan', 'Installment');
    final provider = intent['provider']?.toString();
    final monthlyAmount = (intent['monthlyAmount'] as num?)?.toDouble() ?? 0;
    final totalMonths = (intent['totalMonths'] as int?) ?? 3;
    final currency =
        intent['currency']?.toString() ?? CurrencyService.instance.code;
    final startDate = (intent['date'] as DateTime?) ?? DateTime.now();
    final raw = intent['raw']?.toString() ?? '';

    final parsed = await ParserService.instance.parseText(
      raw,
      groupId: groupId,
    );
    final accounts = await _scopedAccounts(groupId);
    final accountId =
        parsed?.accountId ?? (accounts.length == 1 ? accounts.first.id : null);

    // "spaylater hp 100rb x 6 bln pakai Kas": the account is not part of the
    // name of the plan.
    var cleanTitle = title;
    final names = <String>{
      if (parsed?.accountName != null) parsed!.accountName!,
      for (final a in accounts)
        if (a.id == accountId) a.name,
    };
    for (final n in names) {
      if (n.trim().isEmpty) continue;
      cleanTitle = cleanTitle.replaceAll(
        RegExp('\\b${RegExp.escape(n.trim())}\\b', caseSensitive: false),
        ' ',
      );
    }
    cleanTitle = cleanTitle.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleanTitle.isEmpty) {
      cleanTitle = provider ?? tr('Cicilan', 'Installment');
    }

    final nextDue = advanceDueDate(startDate, 'monthly');
    final plan = InstallmentPlan(
      id: 'inst_${_uuid.v4()}',
      title: cleanTitle,
      provider: provider,
      monthlyAmount: monthlyAmount,
      totalMonths: totalMonths,
      currency: currency,
      startDate: startDate,
      nextDueDate: nextDue,
      accountId: accountId,
      scope: groupId == null ? 'personal' : 'group',
      groupId: groupId,
      createdAt: DateTime.now(),
    );
    await DBService.instance.insertInstallment(plan);

    final payoff = formatLocalizedDate(plan.estimatedPayoffDate, 'MMM yyyy');
    final provPrefix = provider != null ? ' ($provider)' : '';
    return ChatCommandResult(
      handled: true,
      replyText: tr(
        '💳 Cicilan dicatat: ${plan.title}$provPrefix\n'
            '  • ${formatCurrency(monthlyAmount, currencyCode: currency)}/bulan × $totalMonths bulan (total ${formatCurrency(plan.totalContractAmount, currencyCode: currency)})\n'
            '  • Estimasi lunas: $payoff · otomatis masuk hitungan Aman Jajan & Radar Cashflow.',
        '💳 Installment saved: ${plan.title}$provPrefix\n'
            '  • ${formatCurrency(monthlyAmount, currencyCode: currency)}/mo × $totalMonths months (total ${formatCurrency(plan.totalContractAmount, currencyCode: currency)})\n'
            '  • Est. payoff: $payoff · included in Safe-to-Spend & Cashflow Radar.',
      ),
    );
  }

  static Future<ChatCommandResult> _executeInstallmentPay(
    Map<String, dynamic> intent, {
    String? groupId,
    required String messageId,
  }) async {
    final target = intent['target']?.toString().trim() ?? '';
    final amount = (intent['amount'] as num?)?.toDouble() ?? 0;
    final raw = intent['raw']?.toString() ?? '';
    var matches = await DBService.instance.findActiveInstallmentsByTitle(
      target,
      groupId: groupId,
    );
    if (matches.isEmpty) {
      // "bayar cicilan motor 1,2jt" with no tracked plan called "motor" is
      // still a normal expense; do not throw it away.
      if (amount > 0 && raw.isNotEmpty) {
        final plain = await _recordPlainInstallmentExpense(
          raw,
          target: target,
          groupId: groupId,
          messageId: messageId,
        );
        if (plain != null) return plain;
      }
      return ChatCommandResult(
        handled: true,
        replyText: tr(
          '🔍 Tidak ada cicilan aktif yang cocok. Ketik "cek cicilan" untuk melihat daftar cicilan.',
          '🔍 No active installment plan matched. Type "check installments" to view.',
        ),
      );
    }

    if (matches.length > 1) {
      // Prefer an exact name; otherwise never guess which plan to pay.
      final exact = matches
          .where((p) => p.title.toLowerCase() == target.toLowerCase())
          .toList();
      if (exact.length == 1) {
        matches = exact;
      } else {
        final names = matches.map((p) => p.title).join(', ');
        return ChatCommandResult(
          handled: true,
          replyText: tr(
            '🤔 Ada beberapa cicilan: $names. Sebut salah satunya, mis. "bayar cicilan ${matches.first.title}".',
            '🤔 You have several installments: $names. Name one, e.g. "pay installment ${matches.first.title}".',
          ),
        );
      }
    }

    final plan = matches.first;
    if (await wasInstallmentJustPaid(plan)) {
      return ChatCommandResult(
        handled: true,
        replyText: tr(
          '⏱️ Cicilan "${plan.title}" baru saja dibayar (${plan.paidMonths}/${plan.totalMonths}). Tidak dicatat dua kali. Mau bayar bulan berikutnya juga? Coba lagi beberapa menit lagi.',
          '⏱️ "${plan.title}" was just paid (${plan.paidMonths}/${plan.totalMonths}), so it was not recorded twice. To pay the next month too, try again in a few minutes.',
        ),
      );
    }
    final (updated, tx) = await payInstallmentMonth(plan, messageId: messageId);
    return ChatCommandResult(
      handled: true,
      transactions: [tx],
      replyText: updated.isCompleted
          ? tr(
              '🎉 Cicilan "${updated.title}" LUNAS penuh (${updated.paidMonths}/${updated.totalMonths} bulan)!',
              '🎉 Installment "${updated.title}" FULLY PAID (${updated.paidMonths}/${updated.totalMonths} months)!',
            )
          : tr(
              '✅ Pembayaran cicilan "${updated.title}" dicatat (${formatCurrency(updated.monthlyAmount, currencyCode: updated.currency)}).\n'
                  '  • Progress: ${updated.paidMonths}/${updated.totalMonths} bulan · sisa ${formatCurrency(updated.remainingTotal, currencyCode: updated.currency)}.',
              '✅ Paid installment "${updated.title}" (${formatCurrency(updated.monthlyAmount, currencyCode: updated.currency)}).\n'
                  '  • Progress: ${updated.paidMonths}/${updated.totalMonths} months · ${formatCurrency(updated.remainingTotal, currencyCode: updated.currency)} left.',
            ),
    );
  }

  /// Records "bayar cicilan NAME AMOUNT" as an ordinary expense when no
  /// tracked plan matches, and says how to start tracking it.
  static Future<ChatCommandResult?> _recordPlainInstallmentExpense(
    String raw, {
    required String target,
    String? groupId,
    required String messageId,
  }) async {
    final parsed = await ParserService.instance.parseText(
      raw,
      groupId: groupId,
    );
    if (parsed == null || parsed.amount <= 0) return null;
    final now = DateTime.now();
    final label = target.isNotEmpty ? target : (parsed.description ?? '');
    final tx = TransactionModel(
      id: _uuid.v4(),
      messageId: messageId,
      amount: parsed.amount,
      currency: parsed.currency ?? CurrencyService.instance.code,
      category: parsed.category ?? 'Cicilan',
      description: label,
      date: parsed.date ?? now,
      createdAt: now,
      isIncome: false,
      type: 'expense',
      accountId: parsed.accountId,
      scope: groupId == null ? 'personal' : 'group',
      groupId: groupId,
    );
    await TransactionRecorder.record(tx);
    final name = target.isNotEmpty ? target : tr('cicilan', 'installment');
    return ChatCommandResult(
      handled: true,
      transactions: [tx],
      replyText: tr(
        '✅ Pembayaran dicatat: ${formatCurrency(tx.amount, currencyCode: tx.currency)}. '
            'Cicilan "$name" belum dilacak. Mau dilacak? Ketik mis. "cicilan $name ${formatCurrency(tx.amount, currencyCode: tx.currency)} x 12 bln".',
        '✅ Payment recorded: ${formatCurrency(tx.amount, currencyCode: tx.currency)}. '
            'The "$name" installment is not tracked. To track it, type e.g. "installment $name ${formatCurrency(tx.amount, currencyCode: tx.currency)} x 12 months".',
      ),
    );
  }

  /// A payment recorded in the last few minutes means a double tap or a
  /// re-sent message; paying two months at once is never what was meant.
  static Future<bool> wasInstallmentJustPaid(
    InstallmentPlan plan, {
    Duration window = const Duration(minutes: 3),
  }) async {
    final last = await DBService.instance.lastInstallmentPaymentAt(plan.id);
    return last != null && DateTime.now().difference(last) < window;
  }

  /// Shared helper to record one monthly installment payment from Chat or UI.
  static Future<(InstallmentPlan, TransactionModel)> payInstallmentMonth(
    InstallmentPlan plan, {
    String? accountId,
    String? messageId,
  }) async {
    final now = DateTime.now();
    final nextPaid = plan.paidMonths + 1;
    final completed = nextPaid >= plan.totalMonths;
    final resolvedAcc = accountId ?? plan.accountId;

    final tx = TransactionModel(
      id: _uuid.v4(),
      messageId: messageId,
      amount: plan.monthlyAmount,
      currency: plan.currency,
      category: 'Cicilan',
      description:
          '${plan.title} ($nextPaid/${plan.totalMonths}${plan.provider != null ? ' · ${plan.provider}' : ''})',
      date: now,
      createdAt: now,
      isIncome: false,
      type: 'expense',
      accountId: resolvedAcc,
      scope: plan.scope,
      groupId: plan.groupId,
    );
    await TransactionRecorder.record(tx);
    // So that deleting or undoing this payment steps the plan back.
    await DBService.instance.linkInstallmentPayment(tx.id, plan.id);

    final updated = plan.copyWith(
      paidMonths: nextPaid,
      nextDueDate: completed
          ? plan.nextDueDate
          : advanceDueDate(plan.nextDueDate, 'monthly'),
      status: completed ? 'completed' : 'active',
    );
    await DBService.instance.insertInstallment(updated);
    return (updated, tx);
  }
}

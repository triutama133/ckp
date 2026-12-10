import 'dart:math' as math;

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/ledger_rules.dart';
import 'package:catatan_keuangan_pintar/services/category_catalog.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

class HabitQuickTemplate {
  final String key;
  final String label;
  final String type;
  final bool isIncome;
  final double amount;
  final String? category;
  final String? description;
  final String? accountId;
  final String? currency;
  final String chatPhrase;
  final int count;
  final bool isTimeMatch;

  const HabitQuickTemplate({
    required this.key,
    required this.label,
    required this.type,
    required this.isIncome,
    required this.amount,
    this.category,
    this.description,
    this.accountId,
    this.currency,
    required this.chatPhrase,
    required this.count,
    required this.isTimeMatch,
  });
}

/// Learns recurring daily routines from the local ledger and ranks them by
/// frequency and time-of-day affinity so both Chat and Manual Entry offer
/// genuine 1-tap logging.
class SmartSuggestionsService {
  SmartSuggestionsService._();
  static final SmartSuggestionsService instance = SmartSuggestionsService._();

  static int _timeBucket(int hour) {
    if (hour >= 5 && hour < 11) return 0; // morning
    if (hour >= 11 && hour < 15) return 1; // midday/lunch
    if (hour >= 15 && hour < 22) return 2; // evening
    return 3; // late night
  }

  /// The amount on a button: "25rb" reads as money on its own, a bare "25"
  /// does not, so it gets its currency symbol ("$25").
  static String displayAmountLabel(double amount, String? currencyCode) {
    final compact = compactAmountLabel(amount);
    if (compact.endsWith('rb') || compact.endsWith('jt')) return compact;
    final symbol = CurrencySpec.byCode(
      currencyCode ?? CurrencyService.instance.code,
    ).symbol;
    return '$symbol$compact';
  }

  static String compactAmountLabel(double amount) {
    if (amount >= 1000000 && amount % 1000000 == 0) {
      return '${(amount / 1000000).toStringAsFixed(0)}jt';
    }
    if (amount >= 1000000 && (amount / 100000).round() % 10 != 0) {
      return '${(amount / 1000000).toStringAsFixed(1)}jt';
    }
    if (amount >= 1000 && amount % 1000 == 0) {
      return '${(amount / 1000).toStringAsFixed(0)}rb';
    }
    return formatNumber(amount);
  }

  Future<List<HabitQuickTemplate>> loadHabitTemplates({
    String? groupId,
    DateTime? now,
    int limit = 4,
  }) async {
    final txs = await DBService.instance.getRecentTransactions(
      120,
      groupId: groupId,
    );
    return buildTemplatesFromTransactions(txs, now: now, limit: limit);
  }

  static List<HabitQuickTemplate> buildTemplatesFromTransactions(
    List<TransactionModel> txs, {
    DateTime? now,
    int limit = 4,
  }) {
    if (txs.isEmpty) return const [];
    final ref = now ?? DateTime.now();
    final targetBucket = _timeBucket(ref.hour);

    final buckets = <String, List<TransactionModel>>{};
    for (final tx in txs) {
      final isExp = countsAsExpense(
        isIncome: tx.isIncome,
        type: tx.type,
        goalId: tx.goalId,
      );
      final isInc = countsAsIncome(
        isIncome: tx.isIncome,
        type: tx.type,
        goalId: tx.goalId,
      );
      if (!isExp && !isInc) continue;
      if (tx.amount <= 0) continue;

      final cat = (tx.category ?? '').trim();
      final desc = (tx.description ?? '').trim();
      final topic = desc.isNotEmpty ? desc : cat;
      if (topic.isEmpty) continue;

      // Normalize note/category so "Kopi Kenangan" and "kopi kenangan" group together.
      final keyTopic = topic.toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      final bucketKey =
          '${isInc ? 'income' : 'expense'}|${cat.toLowerCase()}|$keyTopic';
      buckets.putIfAbsent(bucketKey, () => []).add(tx);
    }

    final scored = <(double, HabitQuickTemplate)>[];
    for (final entry in buckets.entries) {
      final items = entry.value;
      if (items.length < 2 && txs.length > 6) continue;
      // Most recent transaction is first because getRecentTransactions orders DESC,
      // but sort explicitly just in case a unit test passes arbitrary order.
      items.sort((a, b) => b.date.compareTo(a.date));
      final latest = items.first;

      var bucketMatches = 0;
      for (final tx in items) {
        if (_timeBucket(tx.date.hour) == targetBucket) {
          bucketMatches++;
        }
      }

      final cat = (latest.category ?? '').trim();
      final desc = (latest.description ?? '').trim();
      final topic = desc.isNotEmpty
          ? desc
          : (cat.isNotEmpty ? cat : tr('Transaksi', 'Transaction'));

      final amtStr = compactAmountLabel(latest.amount);
      final isInc = countsAsIncome(
        isIncome: latest.isIncome,
        type: latest.type,
        goalId: latest.goalId,
      );
      final chatPhrase = isInc ? 'terima $topic $amtStr' : '$topic $amtStr';
      // A category name is shown in the app language; a typed note is not.
      final labelTopic = desc.isNotEmpty
          ? desc
          : (cat.isNotEmpty ? CategoryCatalog.displayName(cat) : topic);
      final label =
          '$labelTopic · ${displayAmountLabel(latest.amount, latest.currency)}';

      final recencyHours = math.max(
        1.0,
        ref.difference(latest.date).inHours.abs().toDouble(),
      );
      final score =
          items.length * (bucketMatches > 0 ? 1.75 : 1.0) +
          (24.0 / (recencyHours + 6.0));

      scored.add((
        score,
        HabitQuickTemplate(
          key: entry.key,
          label: label,
          type: isInc ? 'income' : 'expense',
          isIncome: isInc,
          amount: latest.amount,
          category: cat.isEmpty ? null : cat,
          description: desc.isEmpty ? null : desc,
          accountId: latest.accountId,
          currency: latest.currency,
          chatPhrase: chatPhrase,
          count: items.length,
          isTimeMatch: bucketMatches > 0,
        ),
      ));
    }

    scored.sort((a, b) => b.$1.compareTo(a.$1));
    return scored.take(limit).map((e) => e.$2).toList();
  }
}

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:catatan_keuangan_pintar/models/models.dart';
import 'package:catatan_keuangan_pintar/services/chat_logic.dart';

/// What the memory expects for a sentence, with how sure it is.
class MemoryGuess {
  /// The category this person usually uses for these words, or null.
  final String? category;

  /// The account (id) this person usually pays these with, or null.
  final String? accountId;

  const MemoryGuess({this.category, this.accountId});

  static const none = MemoryGuess();
}

/// A small personal memory: which words usually go with which category and
/// which account, learned from what this person actually saves. It is plain
/// counting with recent choices weighing more, so it adapts when habits change,
/// runs on the phone, and never uploads anything.
class ChatMemory {
  ChatMemory();

  /// word → label → weight.
  final Map<String, Map<String, double>> _category = {};
  final Map<String, Map<String, double>> _account = {};

  /// Words kept at most; the least used are dropped first.
  static const maxWords = 600;

  /// How much older choices fade each time the word is seen again.
  static const _fade = 0.92;

  /// Weight a word needs for one label before it is suggested on its own. One
  /// observation can be a one-off, so two are required (the older one has
  /// faded a little, so two observations weigh about 1.9, three about 2.8).
  static const _minCategoryEvidence = 1.8;
  static const _minAccountEvidence = 2.7;

  bool get isEmpty => _category.isEmpty && _account.isEmpty;

  /// Remembers that the words of [text] went with [category] / [accountId].
  void learn(String text, {String? category, String? accountId}) {
    final words = contentWords(text);
    if (words.isEmpty) return;
    final cat = category?.trim() ?? '';
    final acc = accountId?.trim() ?? '';
    for (final w in words) {
      if (cat.isNotEmpty) _bump(_category, w, cat);
      if (acc.isNotEmpty) _bump(_account, w, acc);
    }
    _prune(_category);
    _prune(_account);
  }

  /// The most likely category and account for [text].
  MemoryGuess guess(String text) {
    final words = contentWords(text);
    return MemoryGuess(
      category: _best(
        _category,
        words,
        minEvidence: _minCategoryEvidence,
        minConfidence: 0.65,
      ),
      accountId: _best(
        _account,
        words,
        minEvidence: _minAccountEvidence,
        minConfidence: 0.75,
      ),
    );
  }

  static void _bump(
    Map<String, Map<String, double>> table,
    String word,
    String label,
  ) {
    final row = table.putIfAbsent(word, () => {});
    for (final k in row.keys.toList()) {
      final faded = row[k]! * _fade;
      if (faded < 0.05) {
        row.remove(k);
      } else {
        row[k] = faded;
      }
    }
    row[label] = (row[label] ?? 0) + 1;
  }

  static void _prune(Map<String, Map<String, double>> table) {
    if (table.length <= maxWords) return;
    final byUse = table.entries.toList()
      ..sort((a, b) => _total(a.value).compareTo(_total(b.value)));
    for (final e in byUse.take(table.length - maxWords)) {
      table.remove(e.key);
    }
  }

  static double _total(Map<String, double> row) =>
      row.values.fold(0.0, (a, b) => a + b);

  static String? _best(
    Map<String, Map<String, double>> table,
    Set<String> words, {
    required double minEvidence,
    required double minConfidence,
  }) {
    final score = <String, double>{};
    final evidence = <String, double>{};
    for (final w in words) {
      final row = table[w];
      if (row == null) continue;
      final total = _total(row);
      row.forEach((label, weight) {
        // A word that always meant the same thing counts for more than one
        // that meant many things.
        score[label] = (score[label] ?? 0) + weight / (total + 0.5);
        // Evidence is the strongest single word, not the sum: one sentence
        // with three words is still one observation.
        if (weight > (evidence[label] ?? 0)) evidence[label] = weight;
      });
    }
    if (score.isEmpty) return null;
    String? best;
    for (final label in score.keys) {
      if (best == null || score[label]! > score[best]!) best = label;
    }
    final sum = score.values.fold(0.0, (a, b) => a + b);
    if (evidence[best]! < minEvidence) return null;
    if (score[best]! / sum < minConfidence) return null;
    return best;
  }

  Map<String, dynamic> toJson() => {'category': _category, 'account': _account};

  static ChatMemory fromJson(Map<String, dynamic> json) {
    final m = ChatMemory();
    void read(Object? raw, Map<String, Map<String, double>> into) {
      if (raw is! Map) return;
      raw.forEach((word, row) {
        if (row is! Map) return;
        into[word.toString()] = {
          for (final e in row.entries)
            e.key.toString(): (e.value as num).toDouble(),
        };
      });
    }

    read(json['category'], m._category);
    read(json['account'], m._account);
    return m;
  }
}

/// Keeps the one [ChatMemory] of this phone in SharedPreferences.
class ChatMemoryStore {
  ChatMemoryStore._();
  static final ChatMemoryStore instance = ChatMemoryStore._();

  static const _prefKey = 'chat_memory_v1';
  static const _backfillKey = 'chat_memory_backfilled';

  ChatMemory? _memory;

  Future<ChatMemory> memory() async {
    final cached = _memory;
    if (cached != null) return cached;
    ChatMemory loaded;
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      loaded = raw == null || raw.isEmpty
          ? ChatMemory()
          : ChatMemory.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      loaded = ChatMemory();
    }
    return _memory = loaded;
  }

  Future<void> _save(ChatMemory m) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, jsonEncode(m.toJson()));
    } catch (_) {}
  }

  /// Learns from a transaction that was just saved, however it was entered.
  Future<void> learnFrom(TransactionModel tx) async {
    if (tx.type != 'expense' && tx.type != 'income') return;
    final text = tx.description ?? '';
    final category = tx.category ?? '';
    if (text.trim().isEmpty || category.trim().isEmpty) return;
    final accountId = tx.accountId ?? '';
    final m = await memory();
    m.learn(
      text,
      category: category,
      accountId: accountId.startsWith('saving_') ? null : accountId,
    );
    await _save(m);
  }

  /// First run after the update: learn from the most recent saved history so
  /// the memory is useful straight away. Does nothing the second time.
  Future<void> backfill(
    Future<List<TransactionModel>> Function() recent,
  ) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_backfillKey) == true) return;
      final txs = (await recent()).reversed; // oldest first, newest weigh most
      final m = await memory();
      for (final tx in txs) {
        if (tx.type != 'expense' && tx.type != 'income') continue;
        final text = tx.description ?? '';
        final category = tx.category ?? '';
        if (text.trim().isEmpty || category.trim().isEmpty) continue;
        final accountId = tx.accountId ?? '';
        m.learn(
          text,
          category: category,
          accountId: accountId.startsWith('saving_') ? null : accountId,
        );
      }
      await _save(m);
      await prefs.setBool(_backfillKey, true);
    } catch (_) {}
  }

  /// Test helper.
  void resetForTest() => _memory = null;
}

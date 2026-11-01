/// Pure helpers for the conversational chat: reading quick replies typed as
/// text, and remembering which category the user picks for which words.
/// No I/O here, so everything is unit-testable.

enum ReplyKind { yes, cancel, edit, other }

const _yesWords = {
  'ya',
  'iya',
  'iyaa',
  'yap',
  'yup',
  'yes',
  'y',
  'ok',
  'oke',
  'okay',
  'okey',
  'simpan',
  'betul',
  'benar',
  'sip',
  'siap',
  'lanjut',
  'boleh',
};

const _cancelWords = {
  'batal',
  'tidak',
  'tdk',
  'nggak',
  'ngga',
  'enggak',
  'engga',
  'gak',
  'ga',
  'no',
  'jangan',
  'cancel',
  'stop',
};

const _editWords = {'edit', 'ubah', 'ganti', 'koreksi', 'salah'};

List<String> _letterWords(String text) =>
    RegExp(r'[a-z]+').allMatches(text.toLowerCase()).map((m) => m[0]!).toList();

/// Classifies a short typed answer to a pending question.
///
/// Whole words only: `bayar` is not `ya` and `token` is not `ok`. Anything
/// with digits or more than three words is a new message (`other`). When both
/// a cancel and a yes word appear, cancel wins (the safe choice).
ReplyKind classifyReply(String text, {Set<String> extraYes = const {}}) {
  if (RegExp(r'\d').hasMatch(text)) return ReplyKind.other;
  final words = _letterWords(text);
  if (words.isEmpty || words.length > 3) return ReplyKind.other;
  if (words.any(_cancelWords.contains)) return ReplyKind.cancel;
  if (words.any(_editWords.contains)) return ReplyKind.edit;
  if (words.any((w) => _yesWords.contains(w) || extraYes.contains(w))) {
    return ReplyKind.yes;
  }
  return ReplyKind.other;
}

const _stopWords = {
  'beli',
  'bayar',
  'untuk',
  'buat',
  'dari',
  'ke',
  'di',
  'yang',
  'dan',
  'sama',
  'pakai',
  'tadi',
  'kemarin',
  'lusa',
  'besok',
  'hari',
  'ini',
  'lagi',
  'uang',
  'sudah',
  'udah',
  'tgl',
  'tanggal',
  'bulan',
  'minggu',
  'rupiah',
  'rp',
  'rb',
  'ribu',
  'jt',
  'juta',
  'miliar',
  'milyar',
  'dengan',
  'karena',
  'juga',
  'aku',
  'saya',
  'gue',
  'pas',
  'tapi',
  'atau',
  'pada',
  'oleh',
  'nya',
};

/// The meaningful words of a message: letters only, 3+ chars, no filler or
/// amount units. These are the keys of the learned-category memory.
Set<String> contentWords(String text) => {
  for (final w in _letterWords(text))
    if (w.length >= 3 && !_stopWords.contains(w)) w,
};

const _maxMemory = 500;

/// Returns a copy of [memory] where every content word of [text] maps to
/// [category]. The most recently learned words are kept when the memory is
/// full.
Map<String, String> learnCategory(
  Map<String, String> memory,
  String text,
  String category,
) {
  final out = Map<String, String>.of(memory);
  for (final w in contentWords(text)) {
    out.remove(w); // re-insert so it counts as most recent
    out[w] = category;
  }
  while (out.length > _maxMemory) {
    out.remove(out.keys.first);
  }
  return out;
}

/// The category the user most often chose for words in [text], or null.
String? suggestCategory(Map<String, String> memory, String text) {
  final tally = <String, int>{};
  for (final w in contentWords(text)) {
    final c = memory[w];
    if (c != null) tally[c] = (tally[c] ?? 0) + 1;
  }
  if (tally.isEmpty) return null;
  String? best;
  var bestCount = 0;
  tally.forEach((c, n) {
    if (n > bestCount) {
      best = c;
      bestCount = n;
    }
  });
  return best;
}

/// Orders category names for quick-reply chips: the suggestion first, then
/// the most used, then alphabetical.
List<String> rankCategories(
  List<String> names,
  Map<String, int> usage, {
  String? suggested,
  int max = 6,
}) {
  final unique = names.toSet().toList()
    ..sort((a, b) {
      final byUse = (usage[b] ?? 0).compareTo(usage[a] ?? 0);
      return byUse != 0 ? byUse : a.toLowerCase().compareTo(b.toLowerCase());
    });
  final ranked = <String>[];
  if (suggested != null && suggested.trim().isNotEmpty) ranked.add(suggested);
  for (final n in unique) {
    if (!ranked.contains(n)) ranked.add(n);
  }
  return ranked.take(max).toList();
}

/// Whether a message is worth asking "how much?" about, instead of answering
/// with the generic help text (a lone "halo" should not trigger a question).
bool looksLikeTransactionAttempt(String text) {
  if (RegExp(r'\d').hasMatch(text)) return true;
  return _letterWords(text).length >= 2;
}

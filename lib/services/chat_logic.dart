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

enum FollowUpEditKind { amount, category, account, date, duplicate }

class FollowUpEdit {
  final FollowUpEditKind kind;
  final String value;

  const FollowUpEdit(this.kind, this.value);
}

class ChainedAddFollowUp {
  final String rawEntry;

  const ChainedAddFollowUp(this.rawEntry);
}

/// Detects natural chained additions right after saving an expense/income,
/// such as `"tambah parkir 5rb"`, `"nambah es teh 8rb"`, or `"sekalian tip 10rb"`,
/// so the new entry inherits the previous transaction's date and account when unspecified.
ChainedAddFollowUp? parseChainedAddFollowUp(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty || !RegExp(r'\d').hasMatch(trimmed)) return null;
  final m = RegExp(
    r'^(?:tambah(?:in)?|nambah(?:in)?|plus|sekalian|oh\s+ya\s+sama|sama\s+juga|add)\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (m == null) return null;
  final rest = m.group(1)!.trim();
  if (rest.length < 3 || !RegExp(r'\d').hasMatch(rest)) return null;
  return ChainedAddFollowUp(rest);
}

/// Parses one or more follow-up corrections in a single reply, e.g.
/// `"salah, harusnya 45rb pakai BCA"` -> `[amount: 45rb, account: BCA]`.
List<FollowUpEdit> parseCompoundFollowUpEdits(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return const [];

  final stripped = trimmed.replaceFirst(
    RegExp(
      r'^(?:(?:eh+|oh|oops|ups|loh|lho|maaf|sorry|salah|bukan|keliru)[,!.\s]+)+',
      caseSensitive: false,
    ),
    '',
  );

  // Split either on explicit connectors ("," / "terus" / "dan") or right
  // before a second attribute clause ("45rb pakai BCA", "kemarin kategori Makan").
  final parts = stripped
      .split(
        RegExp(
          r'\s*(?:,|;|\b(?:terus|trus|dan|sama|and|then|also)\b)\s*'
          r'|\s+(?=(?:pakai|pake|via|lewat|use|using|paid\s+with|(?:ganti|ubah|pindah(?:kan)?|change|edit|move)\s+(?:kategori|category|tanggal|tgl|date)|kategori|category)\b)',
          caseSensitive: false,
        ),
      )
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty)
      .toList();

  if (parts.length >= 2) {
    final edits = <FollowUpEdit>[];
    var valid = true;
    for (final part in parts) {
      final parsed = parseFollowUpEdit(part);
      if (parsed == null) {
        valid = false;
        break;
      }
      edits.add(parsed);
    }
    if (valid && edits.isNotEmpty) return edits;
  }

  final single = parseFollowUpEdit(trimmed);
  return single != null ? [single] : const [];
}

/// Detects natural follow-up commands targeting the most recently saved
/// transaction in Chat, such as:
/// - "ubah jadi 35rb" / "ganti jadi 50000" / "change to 15"
/// - "ganti kategori ke Makan" / "pindah ke Transport" / "change category to Food"
/// - "pakai BCA" / "pake gopay" / "paid with cash"
/// - "ubah tanggal kemarin" / "tanggalnya kemarin" / "kemarin"
/// - "duplikat" / "catat lagi" / "repeat"
FollowUpEdit? parseFollowUpEdit(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  final direct = _parseFollowUpCore(trimmed);
  if (direct != null) return direct;

  // People correct themselves with a spoken marker first: "eh salah, harusnya
  // 30rb", "salah, pakai bca", "maksudnya 30rb", "bukan, itu transport".
  // Without the marker these short fragments could be new entries, so they
  // are only read as corrections when the marker is there.
  final marker = RegExp(
    r'^(?:(?:eh+|oh|oops|ups|loh|lho|hmm+|wait|sorry|maaf)[,!.\s]+)*'
    r'(?:(salah|keliru|wrong|bukan|no|nope)(?:\s+(?:input|ketik|nominal))?[,!.\s]+'
    r'|(maksudnya|maksud\s+(?:saya|aku|gue|gw)|i\s+meant|meant)[,\s]+)',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (marker == null) return null;
  var rest = trimmed.substring(marker.end).trim();
  if (rest.isEmpty) return null;
  rest = rest.replaceFirst(
    RegExp(
      r'^(?:itu|yang\s+(?:benar|bener)|yang\s+tadi)\s+',
      caseSensitive: false,
    ),
    '',
  );
  final again = _parseFollowUpCore(rest);
  if (again != null) return again;

  final amount = RegExp(
    r'^(?:(?:harusnya|seharusnya|should\s+be|make\s+it|jadi|ke)\s+)?((?:rp\.?\s*)?[\d.,]+\s*(?:rb|ribu|k|jt|juta|m|miliar|thousand|million)?)$',
    caseSensitive: false,
  ).firstMatch(rest);
  if (amount != null) {
    return FollowUpEdit(FollowUpEditKind.amount, amount.group(1)!.trim());
  }
  // "bukan, itu transport": a name after a "not that" marker is a category.
  final isNegation = (marker.group(1) ?? '').toLowerCase();
  if (const {'salah', 'keliru', 'bukan', 'wrong'}.contains(isNegation) &&
      RegExp(r'^[a-z&][a-z& ]{2,28}$', caseSensitive: false).hasMatch(rest)) {
    return FollowUpEdit(FollowUpEditKind.category, rest);
  }
  return null;
}

FollowUpEdit? _parseFollowUpCore(String input) {
  // "tadi pake gopay", "itu kemarin", "yang tadi jadi 40rb"
  final trimmed = input.replaceFirst(
    RegExp(
      r'^(?:tadi|barusan|yang\s+tadi|yang\s+itu|itu)\s+(?=\S)',
      caseSensitive: false,
    ),
    '',
  );
  final lower = trimmed.toLowerCase();

  if (RegExp(
    r'^(?:duplikat|catat\s+lagi|ulang|ulangi|repeat|same\s+again|again|sekali\s+lagi|sama\s+lagi|yang\s+sama(?:\s+lagi)?|sama\s+(?:kayak|kaya|seperti)\s+(?:tadi|barusan|yang\s+tadi))$',
  ).hasMatch(lower)) {
    return const FollowUpEdit(FollowUpEditKind.duplicate, '');
  }

  // Date correction: only when short and clearly amending date, not a full new expense.
  if (!RegExp(r'\d{3,}').hasMatch(lower) &&
      RegExp(
        r'^(?:(?:ubah|ganti|set|koreksi)\s+(?:tanggal|tgl|date)(?:\s+(?:ke|jadi|to))?\s+|tanggalnya\s+)?(hari\s+ini|kemarin|lusa|today|yesterday|\d{1,2}[\/\-]\d{1,2}(?:[\/\-]\d{2,4})?)$',
      ).hasMatch(lower)) {
    final m = RegExp(
      r'(hari\s+ini|kemarin|lusa|today|yesterday|\d{1,2}[\/\-]\d{1,2}(?:[\/\-]\d{2,4})?)$',
    ).firstMatch(lower);
    if (m != null) {
      return FollowUpEdit(FollowUpEditKind.date, m.group(1)!.trim());
    }
  }

  // Category correction: explicit category change phrases.
  final catMatch = RegExp(
    r'^(?:ganti|ubah|pindah(?:kan)?|change|edit|move)(?:\s+kategori|\s+category)?\s+(?:ke|jadi|to)\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (catMatch != null) {
    final cat = catMatch.group(1)!.trim();
    if (cat.isNotEmpty && !RegExp(r'\d').hasMatch(cat)) {
      return FollowUpEdit(FollowUpEditKind.category, cat);
    }
  }
  final directCatMatch = RegExp(
    r'^(?:kategori(?:nya)?|category)\s*[:=]?\s*(.+)$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (directCatMatch != null) {
    final cat = directCatMatch.group(1)!.trim();
    if (cat.isNotEmpty && !RegExp(r'\d').hasMatch(cat)) {
      return FollowUpEdit(FollowUpEditKind.category, cat);
    }
  }

  // Account correction: "pakai BCA", "pake gopay", "via ovo", "use bca", "paid with cash".
  final accMatch = RegExp(
    r'^(?:pakai|pake|via|lewat|dari|use|using|paid\s+with|with)\s+([a-z0-9\s\-]{2,30})$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (accMatch != null) {
    final acc = accMatch.group(1)!.trim();
    // "dari pak joko 500rb" is a new entry, not an account name.
    if (acc.isNotEmpty && !RegExp(r'\d').hasMatch(acc)) {
      return FollowUpEdit(FollowUpEditKind.account, acc);
    }
  }

  // Amount correction: "ubah jadi 35rb", "revisi 25rb", "koreksi jadi 12.5".
  final amtMatch = RegExp(
    r'^(?:(?:ubah|ganti|revisi|koreksi|edit|change)(?:\s+(?:nominal|jumlah|angka|amount))?(?:\s+(?:yang\s+)?(?:terakhir|barusan|tadi|last(?:\s+one)?|that|it))?(?:\s+(?:jadi|ke|to))?|harusnya|seharusnya|jadi|menjadi|should\s+be|make\s+it)\s+(.+)$',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (amtMatch != null) {
    final rawAmt = amtMatch.group(1)!.trim();
    // Only a bare amount: "ganti oli 50rb" is a new expense, not a correction.
    if (RegExp(
      r'^(?:rp\.?\s*)?[\d.,]+\s*(?:rb|ribu|k|jt|juta|m|miliar|thousand|million)?$',
      caseSensitive: false,
    ).hasMatch(rawAmt)) {
      return FollowUpEdit(FollowUpEditKind.amount, rawAmt);
    }
  }

  return null;
}

/// Pure text-parsing helpers used by ParserService.
/// No I/O or singletons here, so everything is unit-testable.

const _thousandSuffix = r'(?:rb|ribu|thousand|k)';
const _millionSuffix = r'(?:jt|juta|million|m)';
const _billionSuffix = r'(?:miliar|milyar|billion|b)';

double _multiplierFor(String suffix) {
  final s = suffix.trim().toLowerCase();
  if (s.isEmpty) return 1;
  if (s == 'rb' || s == 'ribu' || s == 'thousand' || s == 'k') return 1000;
  if (s == 'jt' || s == 'juta' || s == 'million' || s == 'm') return 1000000;
  if (s == 'miliar' || s == 'milyar' || s == 'billion' || s == 'b')
    return 1000000000;
  return 1;
}

double _parseBase(String raw) => double.tryParse(raw.replaceAll(',', '.')) ?? 0;

/// Parses a plain number written in Indonesian or English style:
/// `1.250.000`, `25,000`, `1,250.50`, `1.250,50`, `12.50`.
double? _parsePlainNumber(String raw) {
  final hasComma = raw.contains(',');
  final hasDot = raw.contains('.');
  String s = raw;

  if (hasComma && hasDot) {
    final lastComma = raw.lastIndexOf(',');
    final lastDot = raw.lastIndexOf('.');
    if (lastDot > lastComma) {
      // English format: 1,250.50
      s = raw.replaceAll(',', '');
    } else {
      // Indonesian/European format: 1.250,50
      s = raw.replaceAll('.', '').replaceAll(',', '.');
    }
  } else if (hasComma) {
    final parts = raw.split(',');
    if (parts.length > 2) {
      s = parts.join();
    } else if (parts.last.length == 3) {
      s = parts.join();
    } else {
      s = raw.replaceAll(',', '.');
    }
  } else if (hasDot) {
    final parts = raw.split('.');
    if (parts.length > 2) {
      s = parts.join();
    } else if (parts.last.length == 3) {
      s = parts.join();
    }
  }
  return double.tryParse(s);
}

/// Detects an explicit currency symbol or code mentioned in [text], returning
/// an ISO 4217 code (`USD`, `EUR`, `GBP`, `SGD`, `MYR`, `AUD`, `JPY`, `IDR`)
/// or `null` when none was stated.
String? parseCurrencyCode(String text) {
  final lower = text.toLowerCase();
  if (RegExp(r'(?:^|\s)s\$\s*\d|\bsgd\b').hasMatch(lower)) return 'SGD';
  if (RegExp(r'(?:^|\s)a\$\s*\d|\baud\b').hasMatch(lower)) return 'AUD';
  if (RegExp(r'\bmyr\b|(?:^|\s)rm\s*\d').hasMatch(lower)) return 'MYR';
  if (RegExp(r'\$\s*\d|\busd\b|\bdollars?\b|\bbucks?\b').hasMatch(lower)) {
    return 'USD';
  }
  if (RegExp(r'€|\beur\b|\beuros?\b').hasMatch(lower)) return 'EUR';
  if (RegExp(r'£|\bgbp\b|\bpounds?\b').hasMatch(lower)) return 'GBP';
  if (RegExp(r'¥|\bjpy\b|\byen\b').hasMatch(lower)) return 'JPY';
  if (RegExp(
    r'\brp\.?\b|\bidr\b|(?:\d\s*|\b)(?:rb|ribu|jt|juta|miliar|milyar)\b',
  ).hasMatch(lower)) {
    return 'IDR';
  }
  return null;
}

/// Extracts a monetary amount from free text.
///
/// Supports quantity × price (`2x 15rb`), suffixes (`35rb`, `1,5jt`, `25k`,
/// `2 miliar`) and plain numbers (`Rp 12.000`). Suffixes must end a word, so
/// `3 kopi` or `2 mangga` are not read as thousands/millions. When only plain
/// numbers are present the largest one wins (`beli 2 roti 15000` → 15000).
/// A discount named in an entry ("baju 250rb diskon 20%", "sepatu 500rb
/// diskon 50rb"): the text without the discount clause, the list price found
/// in it and the price actually paid. [paid] is null when there is no usable
/// discount, so callers keep their normal amount.
class DiscountSplit {
  const DiscountSplit(this.textWithoutDiscount, this.listPrice, this.paid);
  final String textWithoutDiscount;
  final double? listPrice;
  final double? paid;
}

DiscountSplit splitDiscount(String text) {
  final m = RegExp(
    r'\b(?:diskon|discount|potongan|disc|promo|off)\s*(?:sebesar\s*|of\s*)?'
    r'(?:rp\.?\s*)?(\d+(?:[.,]\d+)?)\s*(%|persen|percent|rb|ribu|k|jt|juta)?(?![a-z])',
    caseSensitive: false,
  ).firstMatch(text);
  if (m == null) return DiscountSplit(text, null, null);
  final without = text.replaceRange(m.start, m.end, ' ');
  final price = parseAmount(without);
  if (price == null || price <= 0) return DiscountSplit(text, null, null);
  final unit = (m.group(2) ?? '').toLowerCase();
  double? paid;
  if (unit == '%' || unit == 'persen' || unit == 'percent') {
    final pct = double.tryParse(m.group(1)!.replaceAll(',', '.'));
    if (pct != null && pct > 0 && pct < 100) paid = price * (1 - pct / 100);
  } else {
    final off = parseAmount(
      m
          .group(0)!
          .replaceFirst(
            RegExp(r'^[a-z]+\s*(?:sebesar\s*|of\s*)?', caseSensitive: false),
            '',
          ),
    );
    if (off != null && off > 0 && off < price) paid = price - off;
  }
  return DiscountSplit(without, price, paid);
}

double? parseAmount(String text) {
  final lower = text.toLowerCase();
  final anySuffix = '(?:$_billionSuffix|$_thousandSuffix|$_millionSuffix)';

  final qtyMatch = RegExp(
    r'(\d+)\s*[x×]\s*(\d+(?:[.,]\d+)?)(\s*' + anySuffix + r'\b)?',
  ).firstMatch(lower);
  if (qtyMatch != null) {
    final qty = int.tryParse(qtyMatch.group(1)!) ?? 0;
    final suffix = qtyMatch.group(3) ?? '';
    final base = suffix.isEmpty
        ? (_parsePlainNumber(qtyMatch.group(2)!) ?? 0)
        : _parseBase(qtyMatch.group(2)!);
    final total = qty * base * _multiplierFor(suffix);
    if (total > 0) return total;
  }

  final suffixed = RegExp(
    r'(\d+(?:[,.]\d+)?)\s*(' + anySuffix + r')\b',
  ).firstMatch(lower);
  if (suffixed != null) {
    return _parseBase(suffixed.group(1)!) * _multiplierFor(suffixed.group(2)!);
  }

  double? best;
  for (final m in RegExp(r'\d+(?:[.,]\d+)*').allMatches(lower)) {
    // Skip date-like tokens such as 15/10 or 15-10-2024.
    final before = m.start > 0 ? lower[m.start - 1] : '';
    final after = m.end < lower.length ? lower[m.end] : '';
    if ('/-'.contains(after) && after.isNotEmpty) continue;
    if ('/-'.contains(before) && before.isNotEmpty) continue;
    final value = _parsePlainNumber(m.group(0)!);
    if (value != null && (best == null || value > best)) best = value;
  }
  return best ?? parseSpelledAmount(lower);
}

const _unitWords = {
  'satu': 1,
  'dua': 2,
  'tiga': 3,
  'empat': 4,
  'lima': 5,
  'enam': 6,
  'tujuh': 7,
  'delapan': 8,
  'sembilan': 9,
};

/// Value of the words for 1..999 ("lima puluh", "seratus dua puluh lima"),
/// or null when [words] is not such a phrase.
int? _hundreds(List<String> words) {
  if (words.isEmpty) return null;
  var total = 0;
  var i = 0;
  while (i < words.length) {
    final w = words[i];
    final next = i + 1 < words.length ? words[i + 1] : '';
    if (w == 'seratus') {
      total += 100;
      i++;
    } else if (w == 'sepuluh') {
      total += 10;
      i++;
    } else if (w == 'sebelas') {
      total += 11;
      i++;
    } else if (_unitWords.containsKey(w) && next == 'ratus') {
      total += _unitWords[w]! * 100;
      i += 2;
    } else if (_unitWords.containsKey(w) && next == 'puluh') {
      total += _unitWords[w]! * 10;
      i += 2;
    } else if (_unitWords.containsKey(w) && next == 'belas') {
      total += _unitWords[w]! + 10;
      i += 2;
    } else if (_unitWords.containsKey(w)) {
      total += _unitWords[w]!;
      i++;
    } else {
      return null;
    }
  }
  return total > 0 && total < 1000 ? total : null;
}

/// Reads an amount written in Indonesian words: "lima puluh ribu" → 50000,
/// "seratus ribu" → 100000, "dua juta lima ratus ribu" → 2500000,
/// "seribu" → 1000. Returns null when no such phrase is found.
double? parseSpelledAmount(String text) {
  final words = text
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z\s]'), ' ')
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  const scales = {'miliar': 1e9, 'milyar': 1e9, 'juta': 1e6, 'ribu': 1e3};
  double? best;
  for (var start = 0; start < words.length; start++) {
    var total = 0.0;
    var i = start;
    var matched = false;
    var buf = <String>[];
    while (i < words.length) {
      final w = words[i];
      // "sejuta", "seribu", "semiliar" = one of that scale.
      if (w == 'seribu' || w == 'sejuta' || w == 'semiliar') {
        total += w == 'seribu' ? 1e3 : (w == 'sejuta' ? 1e6 : 1e9);
        matched = true;
        buf = [];
        i++;
        continue;
      }
      if (scales.containsKey(w)) {
        final n = _hundreds(buf);
        if (n == null) break;
        total += n * scales[w]!;
        matched = true;
        buf = [];
        i++;
        continue;
      }
      if (_hundreds([...buf, w]) != null ||
          w == 'seratus' ||
          w == 'sepuluh' ||
          w == 'sebelas' ||
          _unitWords.containsKey(w) ||
          w == 'ratus' ||
          w == 'puluh' ||
          w == 'belas') {
        buf.add(w);
        i++;
        continue;
      }
      break;
    }
    // A trailing group without a scale ("dua juta lima ratus") adds on.
    if (matched && buf.isNotEmpty) total += _hundreds(buf) ?? 0;
    if (matched && total > 0 && (best == null || total > best)) best = total;
    if (matched) break;
  }
  return best;
}

const _weekdays = {
  'senin': 1,
  'monday': 1,
  'selasa': 2,
  'tuesday': 2,
  'rabu': 3,
  'wednesday': 3,
  'kamis': 4,
  'thursday': 4,
  'jumat': 5,
  "jum'at": 5,
  'friday': 5,
  'sabtu': 6,
  'saturday': 6,
  'minggu': 7,
  'sunday': 7,
};

const _months = {
  'jan': 1,
  'januari': 1,
  'january': 1,
  'feb': 2,
  'februari': 2,
  'february': 2,
  'mar': 3,
  'maret': 3,
  'march': 3,
  'apr': 4,
  'april': 4,
  'mei': 5,
  'may': 5,
  'jun': 6,
  'juni': 6,
  'june': 6,
  'jul': 7,
  'juli': 7,
  'july': 7,
  'agu': 8,
  'agt': 8,
  'agustus': 8,
  'august': 8,
  'sep': 9,
  'sept': 9,
  'september': 9,
  'okt': 10,
  'oktober': 10,
  'october': 10,
  'nov': 11,
  'november': 11,
  'des': 12,
  'desember': 12,
  'december': 12,
};

bool _hasWord(String text, String word) =>
    RegExp('(^|[^a-z])${RegExp.escape(word)}(?![a-z])').hasMatch(text);

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

/// Extracts a transaction date from free text, relative to [now].
///
/// Words are matched whole (`satu` is not `sat`). A bare weekday means the
/// most recent such day, today included, because people log past spending;
/// prefix with `depan` (`senin depan`) for the upcoming one.
DateTime? parseDate(String text, {DateTime? now}) {
  final lower = text.toLowerCase();
  final today = _day(now ?? DateTime.now());

  if (lower.contains('hari ini') || _hasWord(lower, 'today')) return today;
  if (_hasWord(lower, 'kemarin') ||
      _hasWord(lower, 'kmrn') ||
      _hasWord(lower, 'yesterday')) {
    return today.subtract(const Duration(days: 1));
  }
  // "3 hari lalu", "2 minggu lalu", "3 days ago", "a week ago"
  final ago = RegExp(
    r'(?<![a-z0-9])(\d{1,3}\s*|an?\s+|se)(hari|minggu|bulan|days?|weeks?|months?)\s+(?:yang\s+)?(?:lalu|ago)\b',
  ).firstMatch(lower);
  if (ago != null) {
    final n = int.tryParse(ago.group(1)!.trim()) ?? 1;
    final unit = ago.group(2)!;
    if (unit.startsWith('hari') || unit.startsWith('day')) {
      return today.subtract(Duration(days: n));
    }
    if (unit.startsWith('minggu') || unit.startsWith('week')) {
      return today.subtract(Duration(days: 7 * n));
    }
    return DateTime(today.year, today.month - n, today.day);
  }
  if (_hasWord(lower, 'lusa')) return today.add(const Duration(days: 2));
  if (_hasWord(lower, 'besok') || _hasWord(lower, 'tomorrow')) {
    return today.add(const Duration(days: 1));
  }

  for (final entry in _weekdays.entries) {
    if (!_hasWord(lower, entry.key)) continue;
    // "minggu ini/lalu/depan" means "this/last/next week", not Sunday.
    if (entry.key == 'minggu' &&
        RegExp(r'minggu\s+(ini|lalu|depan|kemarin)').hasMatch(lower)) {
      continue;
    }
    final upcoming = RegExp(
      '${RegExp.escape(entry.key)}\\s+(depan|besok)|next\\s+${RegExp.escape(entry.key)}',
    ).hasMatch(lower);
    if (upcoming) {
      var days = entry.value - today.weekday;
      if (days <= 0) days += 7;
      return today.add(Duration(days: days));
    }
    var daysBack = today.weekday - entry.value;
    if (daysBack < 0) daysBack += 7;
    return today.subtract(Duration(days: daysBack));
  }

  // Numeric: 15/10, 15-10-2024, 15/10/24
  final numeric = RegExp(
    r'(?<![\d.,])(\d{1,2})[/\-](\d{1,2})(?:[/\-](\d{2,4}))?(?![\d])',
  ).firstMatch(lower);
  if (numeric != null) {
    final d = int.parse(numeric.group(1)!);
    final mo = int.parse(numeric.group(2)!);
    var y = int.tryParse(numeric.group(3) ?? '') ?? today.year;
    if (y < 100) y += 2000;
    if (d >= 1 && d <= 31 && mo >= 1 && mo <= 12) return DateTime(y, mo, d);
  }

  // "15 oktober", "tgl 15 okt 2024"
  for (final m in RegExp(
    r'(\d{1,2})\s+([a-z]+)(?:\s+(\d{4}))?',
  ).allMatches(lower)) {
    final mo = _months[m.group(2)];
    final d = int.parse(m.group(1)!);
    if (mo == null || d < 1 || d > 31) continue;
    final y = int.tryParse(m.group(3) ?? '') ?? today.year;
    return DateTime(y, mo, d);
  }

  // "oktober 15", "okt 15 2024"
  for (final m in RegExp(
    r'(?<![a-z])([a-z]+)\s+(\d{1,2})(?![\d.,])(?:\s+(\d{4}))?',
  ).allMatches(lower)) {
    final mo = _months[m.group(1)];
    final d = int.parse(m.group(2)!);
    if (mo == null || d < 1 || d > 31) continue;
    final y = int.tryParse(m.group(3) ?? '') ?? today.year;
    return DateTime(y, mo, d);
  }

  return null;
}

int levenshtein(String s, String t) {
  if (s == t) return 0;
  if (s.isEmpty) return t.length;
  if (t.isEmpty) return s.length;
  final v0 = List<int>.generate(t.length + 1, (i) => i);
  final v1 = List<int>.filled(t.length + 1, 0);
  for (var i = 0; i < s.length; i++) {
    v1[0] = i + 1;
    for (var j = 0; j < t.length; j++) {
      final cost = s[i] == t[j] ? 0 : 1;
      final a = v1[j] + 1, b = v0[j + 1] + 1, c = v0[j] + cost;
      v1[j + 1] = a < b ? (a < c ? a : c) : (b < c ? b : c);
    }
    for (var j = 0; j < v0.length; j++) {
      v0[j] = v1[j];
    }
  }
  return v1[t.length];
}

/// Case-insensitive similarity in [0, 1] based on edit distance.
double similarity(String a, String b) {
  a = a.toLowerCase();
  b = b.toLowerCase();
  final maxLen = a.length > b.length ? a.length : b.length;
  if (maxLen == 0) return 1.0;
  return 1.0 - (levenshtein(a, b) / maxLen);
}

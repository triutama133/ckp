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

/// Spoken money slang, worth a fixed number of rupiah each.
const _slangAmounts = {
  'seceng': 1000.0,
  'goceng': 5000.0,
  'ceban': 10000.0,
  'gocap': 50000.0,
  'goban': 50000.0,
  'cepek': 100000.0,
};

const _smallCounts = {
  'satu': 1,
  'dua': 2,
  'tiga': 3,
  'empat': 4,
  'lima': 5,
  'enam': 6,
  'tujuh': 7,
  'delapan': 8,
  'sembilan': 9,
  'sepuluh': 10,
};

/// Amounts written the way people talk, which the suffix rules do not reach:
/// "1jt500" (1.500.000), "1jt 500rb", "setengah juta", "dua setengah juta",
/// "goceng", "2 ceban". Null when [lower] has none of them.
double? _spokenAmount(String lower) {
  // 1jt500 / 2jt300 (bare digits stuck to the unit), 1jt 500rb / 2jt 300k.
  final stuck = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(?:jt|juta)(\d{1,3})(?![\d.,a-z])',
  ).firstMatch(lower);
  if (stuck != null) {
    return _parseBase(stuck.group(1)!) * 1e6 +
        (double.tryParse(stuck.group(2)!) ?? 0) * 1000;
  }
  final spaced = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(?:jt|juta)\s*(\d{1,3}(?:[.,]\d+)?)\s*(?:rb|ribu|k)(?![a-z])',
  ).firstMatch(lower);
  if (spaced != null) {
    return _parseBase(spaced.group(1)!) * 1e6 +
        _parseBase(spaced.group(2)!) * 1000;
  }

  // "setengah juta", "dua setengah juta", "2 setengah jt".
  final half = RegExp(
    r'(?:\b(\d+|satu|dua|tiga|empat|lima|enam|tujuh|delapan|sembilan|sepuluh)\s+)?'
    r'\bsetengah\s+(juta|jt|ribu|rb)(?![a-z])',
  ).firstMatch(lower);
  if (half != null) {
    final whole = half.group(1);
    final n = whole == null
        ? 0
        : (int.tryParse(whole) ?? _smallCounts[whole] ?? 0);
    return (n + 0.5) * _multiplierFor(half.group(2)!);
  }

  // "goceng", "2 ceban", "dua goceng".
  final slang = RegExp(
    r'(?:\b(\d+|satu|dua|tiga|empat|lima|enam|tujuh|delapan|sembilan|sepuluh)\s*)?'
    r'\b(seceng|goceng|ceban|gocap|goban|cepek)\b',
  ).firstMatch(lower);
  if (slang != null) {
    final c = slang.group(1);
    final n = c == null ? 1 : (int.tryParse(c) ?? _smallCounts[c] ?? 1);
    return n * _slangAmounts[slang.group(2)!]!;
  }
  return null;
}

/// "20rb x3", "@20rb x3", "3 kopi 15rb per gelas", "2 kopi @25k": the price is
/// per piece, so the total is price × pieces. Null when the text does not say
/// the price is per piece.
double? _perPieceTotal(String lower) {
  final price = RegExp(
    r'(\d+(?:[,.]\d+)?)\s*(?:rb|ribu|k|jt|juta)(?:an)?(?![a-z])',
  ).firstMatch(lower);
  if (price == null) return null;
  final unit =
      _parseBase(price.group(1)!) *
      _multiplierFor(
        RegExp(r'[a-z]+$')
            .firstMatch(price.group(0)!)!
            .group(0)!
            .replaceFirst(RegExp(r'an$'), ''),
      );
  if (unit <= 0) return null;

  // "...20rb x3" / "...20rb ×3"
  final after = RegExp(
    r'^\s*[x×]\s*(\d{1,3})(?![\d.,a-z])',
  ).firstMatch(lower.substring(price.end));
  if (after != null) {
    final n = int.parse(after.group(1)!);
    if (n > 0) return unit * n;
  }

  // "@20rb", "15rb per gelas", "15rb each", "15rb/pcs" with a count before it.
  final perMarker = RegExp(
    r'@\s*$|^\s*(?:per\s+[a-z]+|each|ea|apiece|satuan|/\s*[a-z]+)\b',
  );
  final before = lower.substring(0, price.start);
  final hasMarker =
      before.trimRight().endsWith('@') ||
      perMarker.hasMatch(lower.substring(price.end));
  if (!hasMarker) return null;
  final count = RegExp(
    r'(?<![\d.,/-])(\d{1,2})(?![\d.,/-])(?!\s*(?:(?:rb|ribu|k|jt|juta)(?![a-z])|%|x\b))',
  ).allMatches(before).toList();
  if (count.isEmpty) return null;
  final n = int.parse(count.first.group(1)!);
  return n > 1 ? unit * n : null;
}

double? parseAmount(String text) {
  final lower = text.toLowerCase();
  final anySuffix = '(?:$_billionSuffix|$_thousandSuffix|$_millionSuffix)';

  final spoken = _spokenAmount(lower);
  if (spoken != null) return spoken;
  final perPiece = _perPieceTotal(lower);
  if (perPiece != null) return perPiece;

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

  // "20ribuan" / "5jutaan" mean about that much, so they read as 20rb / 5jt.
  final suffixed = RegExp(
    r'(\d+(?:[,.]\d+)?)\s*(' + anySuffix + r'|ribuan|jutaan)\b',
  ).firstMatch(lower);
  if (suffixed != null) {
    return _parseBase(suffixed.group(1)!) *
        _multiplierFor(suffixed.group(2)!.replaceFirst(RegExp(r'an$'), ''));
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
  'dec': 12,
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

  // 2026-12-11 (ISO) must not be read as day-month "12-11".
  final iso = RegExp(
    r'(?<![\d.,/-])(\d{4})-(\d{1,2})-(\d{1,2})(?![\d])',
  ).firstMatch(lower);
  if (iso != null) {
    final y = int.parse(iso.group(1)!);
    final mo = int.parse(iso.group(2)!);
    final d = int.parse(iso.group(3)!);
    if (mo >= 1 && mo <= 12 && d >= 1 && d <= 31) return DateTime(y, mo, d);
  }

  if (lower.contains('hari ini') || _hasWord(lower, 'today')) return today;
  // "kemarin lusa" is two days back, not yesterday.
  if (RegExp(
    r'kemarin\s+(?:lusa|dulu)|day\s+before\s+yesterday',
  ).hasMatch(lower)) {
    return today.subtract(const Duration(days: 2));
  }
  // "senin kemarin", "jumat lalu": that weekday, always before today.
  for (final entry in _weekdays.entries) {
    if (entry.key == 'minggu' || entry.key == 'sunday') continue;
    if (RegExp(
      '(?<![a-z])${RegExp.escape(entry.key)}\\s+(?:yang\\s+)?(?:kemarin|lalu)(?![a-z])',
    ).hasMatch(lower)) {
      var back = today.weekday - entry.value;
      if (back <= 0) back += 7;
      return today.subtract(Duration(days: back));
    }
  }
  // Last night: counts as yesterday while it is still morning.
  if (_hasWord(lower, 'semalam')) {
    return today.subtract(const Duration(days: 1));
  }
  if (lower.contains('tadi malam') || lower.contains('last night')) {
    return (now ?? DateTime.now()).hour < 12
        ? today.subtract(const Duration(days: 1))
        : today;
  }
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
  // "minggu lalu" / "pekan lalu": a week back. "bulan lalu": a month back.
  if (RegExp(
    r'(?<![a-z])(?:minggu|pekan)\s+(?:yang\s+)?lalu(?![a-z])',
  ).hasMatch(lower)) {
    return today.subtract(const Duration(days: 7));
  }
  if (RegExp(r'(?<![a-z])bulan\s+(?:yang\s+)?lalu(?![a-z])').hasMatch(lower)) {
    return DateTime(today.year, today.month - 1, today.day);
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

  // "oktober 15", "okt 15 2024", "desember 11, 2026"
  for (final m in RegExp(
    r'(?<![a-z])([a-z]+)\s+(\d{1,2})(?!\d)(?![.,]\d)(?:,?\s+(\d{4}))?',
  ).allMatches(lower)) {
    final mo = _months[m.group(1)];
    final d = int.parse(m.group(2)!);
    if (mo == null || d < 1 || d > 31) continue;
    final y = int.tryParse(m.group(3) ?? '') ?? today.year;
    return DateTime(y, mo, d);
  }

  // "tgl 5", "tanggal 5": that day of this month, or of last month when the
  // day has not come yet (people log what already happened).
  final dayOnly = RegExp(
    r'(?<![a-z])(?:tgl|tanggal)\.?\s*(\d{1,2})(?![\d/\-.,])',
  ).firstMatch(lower);
  if (dayOnly != null) {
    final d = int.parse(dayOnly.group(1)!);
    if (d >= 1 && d <= 31) {
      var month = today.month;
      var year = today.year;
      if (d > today.day) {
        month -= 1;
        if (month < 1) {
          month = 12;
          year -= 1;
        }
      }
      if (d <= DateTime(year, month + 1, 0).day)
        return DateTime(year, month, d);
    }
  }

  return null;
}

/// Every month word [parseDate] understands, longest first, for building
/// patterns ("des|desember|december|...").
final String _monthAlternatives =
    (_months.keys.toList()..sort((a, b) => b.length.compareTo(a.length))).join(
      '|',
    );

final String _weekdayAlternatives =
    (_weekdays.keys.where((k) => k != 'minggu' && k != 'sunday').toList()
          ..sort((a, b) => b.length.compareTo(a.length)))
        .map(RegExp.escape)
        .join('|');

/// The ways a date is written, as a regex fragment (no anchors, no groups
/// that callers rely on): "11 Desember 2026", "Jumat, 12 Des", "Desember 11,
/// 2026", "2026-12-11", "11/12", "kemarin", "senin kemarin", "2 hari lalu".
final String _dateCore =
    '(?:'
    // "Jumat, 11 Desember 2026", "11 des", "11 Desember"
    '(?:(?:$_weekdayAlternatives|minggu)\\s*,?\\s+)?\\d{1,2}\\s+(?:$_monthAlternatives)\\b(?:\\s*,?\\s*\\d{4}\\b)?'
    // "Desember 11, 2026", "December 11" (not "des 10rb": that is an amount)
    '|(?:$_monthAlternatives)\\s+\\d{1,2}(?!\\d|[.,]\\d|\\s*(?:rb|ribu|k|jt|juta)\\b)(?:\\s*,\\s*\\d{4}\\b)?'
    // 2026-12-11, 11-12-2026, 11/12/2026, 11/12
    r'|\d{4}-\d{1,2}-\d{1,2}(?!\d)'
    r'|\d{1,2}[/-]\d{1,2}[/-]\d{2,4}(?!\d)'
    r'|\d{1,2}/\d{1,2}(?![\d/])'
    // relative words
    '|hari\\s+ini|kemarin\\s+(?:lusa|dulu)|kemarin|semalam|tadi\\s+malam|today|yesterday'
    '|(?:$_weekdayAlternatives)(?:\\s+(?:yang\\s+)?(?:kemarin|lalu))?'
    '|(?:\\d{1,2}|se)\\s*(?:hari|minggu|bulan)\\s+(?:yang\\s+)?lalu'
    '|(?:minggu|pekan)\\s+(?:yang\\s+)?lalu|bulan\\s+(?:yang\\s+)?lalu'
    ')';

const _dateWord = r'(?:(?:pada\s+)?(?:tanggal|tgl)\.?\s*|date\s*:?\s*|on\s+)';

/// Matches a date written anywhere in a text, so a note can drop it
/// ("5 desember beli buku" -> "beli buku").
final RegExp dateExpressionRegex = RegExp(
  '(?<![a-z0-9])(?:$_dateWord)?(?:$_dateCore)(?![a-z0-9])',
  caseSensitive: false,
);

/// A date written at the very start of [text], as a heading for what follows:
/// "Tanggal 11 Desember 2026 jajan 10rb", "Jumat, 12 Des: kopi 20rb",
/// "kemarin jajan 5rb", "2026-12-11 baju 150rb". Returns the date and the text
/// after it, or null when [text] does not begin with a date.
({DateTime date, String rest})? splitLeadingDate(String text, {DateTime? now}) {
  final trimmed = text.replaceFirst(RegExp(r'^[\s\-–•*·]+'), '');
  if (trimmed.isEmpty) return null;
  final lead = RegExp(
    '^(?:$_dateWord)?(?:$_dateCore'
    // "tgl 5": a bare day is a date only after "tgl"/"tanggal" ("5 kopi 20rb"
    // is not one).
    r'|(?<=(?:tgl|tanggal)\.?\s*)\d{1,2}(?![\d/.,\-]|\s*(?:rb|ribu|k|jt|juta)\b))'
    r'(?![a-z0-9])\s*[:,\-–]?\s*',
    caseSensitive: false,
  ).firstMatch(trimmed);
  if (lead == null) return null;
  final date = parseDate(lead.group(0)!, now: now);
  if (date == null) return null;
  return (date: date, rest: trimmed.substring(lead.end).trim());
}

/// A date written at the very end of [text] ("... semua dari BRI tanggal 11
/// desember"): the date and the text before it, or null.
({DateTime date, String rest})? splitTrailingDate(
  String text, {
  DateTime? now,
}) {
  final m = RegExp(
    '[\\s,]*(?:$_dateWord)?(?:$_dateCore'
    r'|(?<=(?:tgl|tanggal)\.?\s*)\d{1,2})[\s.!]*$',
    caseSensitive: false,
  ).firstMatch(text);
  if (m == null) return null;
  final date = parseDate(m.group(0)!, now: now);
  if (date == null) return null;
  return (date: date, rest: text.substring(0, m.start).trim());
}

/// One part of a longer message: the entries written under one date heading,
/// or between blank lines. [date] is the heading's date (null when the block
/// has none) and applies to every entry in [text] that names no date itself.
class BulkBlock {
  const BulkBlock(this.text, this.date);
  final String text;
  final DateTime? date;
}

/// Cuts a long message into blocks at blank lines and at every sentence or
/// line that starts with a date ("Tanggal 12 Desember 2026 jajan 50rb, ...").
/// Returns null for an ordinary message: one block with no date heading.
///
///   Tanggal 11 Desember 2026 jajan 10rb, beli baju 150rb. Semua dari BRI.
///
///   Tanggal 12 Desember 2026 jajan 50rb. Semua dari Bank Jago
///
/// gives two blocks, the first dated 11 Desember with the "Semua dari BRI"
/// clause still in its text so the caller can read the account from it.
List<BulkBlock>? splitBulkBlocks(String text, {DateTime? now}) {
  final blocks = <BulkBlock>[];
  DateTime? curDate;
  var curParts = <String>[];
  var open = false;
  DateTime? carry; // a heading on its own, waiting for the entries under it

  void flush() {
    if (!open) return;
    final body = curParts.join('\n').trim();
    if (body.isEmpty && curDate != null) {
      carry = curDate; // heading only: the next block gets it
    } else if (body.isNotEmpty) {
      blocks.add(BulkBlock(body, curDate ?? carry));
      carry = null;
    }
    curDate = null;
    curParts = <String>[];
    open = false;
  }

  for (final line in text.replaceAll('\r', '').split('\n')) {
    if (line.trim().isEmpty) {
      flush();
      continue;
    }
    for (final sentence in line.split(RegExp(r'(?<=[.!?])\s+'))) {
      final t = sentence.trim();
      if (t.isEmpty) continue;
      final lead = splitLeadingDate(t, now: now);
      if (lead != null) {
        flush();
        open = true;
        curDate = lead.date;
        if (lead.rest.isNotEmpty) curParts.add(lead.rest);
      } else {
        open = true;
        curParts.add(t);
      }
    }
  }
  flush();

  if (blocks.isEmpty) return null;
  if (blocks.length == 1 && blocks.first.date == null) return null;
  return blocks;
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

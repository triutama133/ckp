import 'dart:math' as math;

import 'package:catatan_keuangan_pintar/models/models.dart';
import 'package:catatan_keuangan_pintar/services/category_catalog.dart';

class SemanticIntentPrediction {
  final String intent;
  final String? queryType;
  final double confidence;

  const SemanticIntentPrediction({
    required this.intent,
    this.queryType,
    required this.confidence,
  });
}

class SemanticCategoryPrediction {
  final String category;
  final String type;
  final double score;

  const SemanticCategoryPrediction({
    required this.category,
    required this.type,
    required this.score,
  });
}

/// Level-2 on-device semantic text engine built with subword character
/// n-grams, Indonesian/English affix normalization, and weighted cosine
/// similarity.
///
/// Runs synchronously in <1 ms on both Android and iOS with zero model
/// downloads, powering both natural conversational intent recognition and
/// unseen category inference as a deterministic complement to rule matching.
class SemanticTextEngine {
  SemanticTextEngine._();
  static final SemanticTextEngine instance = SemanticTextEngine._();

  static const _commonStopWords = <String>{
    'aku',
    'saya',
    'gue',
    'gw',
    'kamu',
    'ini',
    'itu',
    'yang',
    'dan',
    'atau',
    'sama',
    'dengan',
    'buat',
    'untuk',
    'bayar',
    'beli',
    'pakai',
    'pake',
    'via',
    'lewat',
    'dari',
    'ke',
    'di',
    'yg',
    'ya',
    'sih',
    'nih',
    'dong',
    'deh',
    'kah',
    'kok',
    'banget',
    'bgt',
    'bisa',
    'ada',
    'the',
    'my',
    'for',
    'and',
    'is',
    'are',
    'to',
    'of',
    'in',
    'on',
    'me',
  };

  static const Map<String, List<String>> _intentPrototypes = {
    'why_spend': [
      'kenapa bulan ini boros banget ya',
      'kenapa pengeluaran membengkak naik',
      'kok duit cepat habis ya bulan ini',
      'boros gara gara apa ya akhir ini',
      'penyebab uang habis pengeluaran melonjak',
      'boncos karena apa aja sih',
      'why did i spend so much this month',
      'what caused my spending spike',
      'why is my money running out fast',
    ],
    'safe_spend': [
      'masih aman jajan hari ini gak',
      'batas aman belanja harian sekarang berapa',
      'jatah jajan per hari masih cukup gak',
      'boleh jajan berapa hari ini biar aman',
      'how much can i safely spend today',
      'what is my safe daily allowance',
    ],
    'cashflow': [
      'kondisi dompet sampai gajian aman gak',
      'proyeksi arus kas akhir bulan aman',
      'kuat sampai tanggal gajian gak ya',
      'tagihan bentar lagi apa aja yang bakal keluar',
      'will my cash cover upcoming bills until payday',
      'cashflow forecast and upcoming bills',
    ],
    'top_expense': [
      'uangku larinya kemana aja sih',
      'paling sering keluar duit buat apa',
      'pos pengeluaran terbesar bulan ini apa',
      'biggest spending category where money goes',
      'where did all my money go',
    ],
    'compare': [
      'lebih hemat bulan ini atau bulan lalu',
      'naik turun pengeluaran dibanding kemarin',
      'perbandingan keuangan bulan lalu vs sekarang',
      'compare this month spending with last month',
    ],
    'installment': [
      'beban cicilan paylaterku tinggal berapa',
      'daftar angsuran spaylater kredivo belum lunas',
      'sisa tenor cicilan bulanan berapa lagi',
      'remaining paylater and installment schedule',
    ],
    'iou': [
      'siapa aja yang masih punya hutang ke aku',
      'daftar talangan dan reimburse belum dibayar',
      'yang belum balikin duit siapa aja ya',
      'open receivables and who owes me money',
    ],
    'budget': [
      'anggaran belanja bulan ini masih aman gak',
      'sisa limit budget makan jajan berapa',
      'how much budget is remaining this month',
    ],
    'goal': [
      'progres tabungan impian udah sampai mana',
      'kurang berapa lagi biar target tercapai',
      'savings goal progress check',
    ],
  };

  // Additional real-world merchant/colloquial hints layered onto
  // CategoryCatalog.all so unseen daily terms classify cleanly.
  static const Map<String, List<String>> _extraCategorySeeds = {
    'Food & Drinks': [
      'martabak',
      'nasgor',
      'mie ayam',
      'sebalk',
      'seblak',
      'pempek',
      'siomay',
      'mixue',
      'haus',
      'janji jiwa',
      'kopi kenangan',
      'fore',
      'tomoro',
      'ngopiin',
      'es teh',
      'cilok',
      'somay',
      'geprek',
    ],
    'Groceries': [
      'galon',
      'aqua',
      'gas lpg',
      'elpiji',
      'beras',
      'indomaret',
      'alfamart',
      'superindo',
      'sayurbox',
      'sembako',
      'sabun cuci',
      'deterjen',
    ],
    'Personal Care': [
      'skincare',
      'sunscreen',
      'skintific',
      'wardah',
      'somethinc',
      'parfum',
      'barber',
      'cukur',
      'potong rambut',
      'salon',
      'creambath',
      ' facial',
      'bodywash',
    ],
    'Pets': [
      'whiskas',
      'royal canin',
      'kucing',
      'anjing',
      'pasir kucing',
      'petshop',
      'vaksin hewan',
      'grooming kucing',
    ],
    'Phone & Data': [
      'kuota',
      'telkomsel',
      'xl',
      'indosat',
      'byu',
      'pulsa',
      'paket data',
      'indihome',
      'biznet',
      'wifi',
    ],
    'Entertainment': [
      'zoom pro',
      'chatgpt',
      'spotify',
      'youtube premium',
      'netflix',
      'steam',
      'topup game',
      'mlbb',
      'valorant',
      'bioskop',
      'cgv',
      'xxi',
    ],
    'Vehicle Care': [
      'ganti oli',
      'servis motor',
      'servis mobil',
      'tambal ban',
      'cuci motor',
      'cuci mobil',
      'samsat',
      'stnk',
      'pajak kendaraan',
      'bengkel',
    ],
    'Transport': [
      'parkir',
      'parkiran',
      'e-toll',
      'etoll',
      'flazz',
      'jaklingko',
      'krl',
      'mrt',
      'lrt',
      'gojek',
      'grab',
      'maxim',
      'gocar',
    ],
    'Fuel': ['pertalite', 'pertamax', 'pertamina', 'shell', 'vivo', 'spbu'],
    'Installments & Debt': [
      'spaylater',
      'kredivo',
      'akulaku',
      'gopaylater',
      'cicilan',
      'angsuran',
      'kpr',
      'kartu kredit',
    ],
    'Health': [
      'apotek',
      'apotik',
      'panadol',
      'vitamin',
      'paracetamol',
      'halodoc',
      'alodokter',
      'klinik',
      'bpjs',
      'dokter gigi',
    ],
  };

  late final Map<String, _SparseVec> _intentVectors = _buildIntentVectors();
  late final List<_CategoryProto> _builtinCatVectors =
      _buildBuiltinCategoryVectors();

  Map<String, _SparseVec> _buildIntentVectors() {
    final out = <String, _SparseVec>{};
    _intentPrototypes.forEach((key, phrases) {
      out[key] = _SparseVec.fromTokensAndNgrams(phrases.join(' '));
    });
    return out;
  }

  List<_CategoryProto> _buildBuiltinCategoryVectors() {
    // Average centroid across seeds plus individual seed phrase vectors so a
    // category with 40 keywords does not dilute exact matches like "galon".
    return [
      for (final def in CategoryCatalog.all)
        _CategoryProto(
          category: def.stored,
          type: def.type,
          centroid: _SparseVec.fromTokensAndNgrams(
            [
              def.stored,
              def.idName,
              ...def.keywords,
              ...def.aliases,
              ...?_extraCategorySeeds[def.stored],
            ].join(' '),
          ),
          phrases: [
            _SparseVec.fromTokensAndNgrams('${def.stored} ${def.idName}'),
            for (final kw in [
              ...def.keywords,
              ...?_extraCategorySeeds[def.stored],
            ])
              _SparseVec.fromTokensAndNgrams(kw),
          ],
        ),
    ];
  }

  /// Predicts a conversational query intent when explicit regex rules fail.
  /// Returns null when the input has numeric transaction hints, is too short,
  /// or does not closely match any finance intent prototype.
  SemanticIntentPrediction? classifyIntent(String text) {
    final cleaned = text
        .toLowerCase()
        .replaceAll(RegExp(r'[?!.,/\\]+'), ' ')
        .trim();
    if (cleaned.isEmpty || RegExp(r'\d').hasMatch(cleaned)) return null;

    final meaningfulWords = _tokens(
      cleaned,
    ).where((w) => w.length >= 3 && !_commonStopWords.contains(w)).toList();
    if (meaningfulWords.length < 2) return null;

    final queryVec = _SparseVec.fromTokensAndNgrams(meaningfulWords.join(' '));
    if (queryVec.norm == 0) return null;

    final scored = <MapEntry<String, double>>[];
    _intentVectors.forEach((key, proto) {
      final sim = queryVec.cosine(proto);
      scored.add(MapEntry(key, sim));
    });
    scored.sort((a, b) => b.value.compareTo(a.value));
    if (scored.isEmpty) return null;

    final best = scored.first;
    final secondScore = scored.length > 1 ? scored[1].value : 0.0;

    // Require both strong cosine similarity and clear margin over runner-up.
    if (best.value < 0.28 || (best.value - secondScore) < 0.035) {
      return null;
    }

    return SemanticIntentPrediction(
      intent: 'query',
      queryType: best.key,
      confidence: best.value.clamp(0.45, 0.89),
    );
  }

  /// Predicts the closest semantic category for unseen words, typos, and
  /// affixed Indonesian/English terms across both built-in and custom user categories.
  SemanticCategoryPrediction? predictCategory(
    String text, {
    String? preferredType,
    List<Category> customCategories = const [],
  }) {
    final cleaned = text
        .toLowerCase()
        .replaceAll(RegExp(r'\d+(?:[.,]\d+)?'), ' ')
        .trim();
    final words = _tokens(
      cleaned,
    ).where((w) => w.length >= 3 && !_commonStopWords.contains(w)).toList();
    if (words.isEmpty) return null;

    final inputVec = _SparseVec.fromTokensAndNgrams(words.join(' '));
    if (inputVec.norm == 0) return null;

    String? bestCategory;
    String bestType = preferredType ?? 'expense';
    double bestScore = 0.0;

    void checkCandidate(
      String name,
      String type,
      _SparseVec centroid, [
      List<_SparseVec> phrases = const [],
    ]) {
      if (preferredType != null &&
          preferredType.isNotEmpty &&
          type != preferredType) {
        return;
      }
      var score = centroid.cosine(inputVec);
      for (final p in phrases) {
        final ps = inputVec.cosine(p);
        if (ps > score) score = ps;
      }
      if (score > bestScore) {
        bestScore = score;
        bestCategory = name;
        bestType = type;
      }
    }

    for (final c in customCategories) {
      final textSeed = '${c.name} ${c.keywords ?? ''}'.replaceAll(',', ' ');
      if (textSeed.trim().isEmpty) continue;
      checkCandidate(c.name, c.type, _SparseVec.fromTokensAndNgrams(textSeed));
    }

    for (final proto in _builtinCatVectors) {
      checkCandidate(proto.category, proto.type, proto.centroid, proto.phrases);
    }

    if (bestCategory == null || bestScore < 0.34) return null;
    return SemanticCategoryPrediction(
      category: bestCategory!,
      type: bestType,
      score: bestScore,
    );
  }

  static List<String> _tokens(String text) => RegExp(
    r'[a-z]+',
  ).allMatches(text.toLowerCase()).map((m) => m[0]!).toList();

  static String _stemIndonesianToken(String token) {
    var t = token;
    if (t.length > 5) {
      for (final suffix in const ['nya', 'kan', 'an', 'in']) {
        if (t.endsWith(suffix) && t.length - suffix.length >= 3) {
          t = t.substring(0, t.length - suffix.length);
          break;
        }
      }
    }
    if (t.length > 5) {
      for (final prefix in const ['meng', 'meny', 'pem', 'pen', 'ber', 'ter']) {
        if (t.startsWith(prefix) && t.length - prefix.length >= 3) {
          t = t.substring(prefix.length);
          break;
        }
      }
    } else if (t.length > 4 && t.startsWith('ng')) {
      t = t.substring(2);
    }
    return t;
  }
}

class _CategoryProto {
  final String category;
  final String type;
  final _SparseVec centroid;
  final List<_SparseVec> phrases;

  const _CategoryProto({
    required this.category,
    required this.type,
    required this.centroid,
    required this.phrases,
  });
}

class _SparseVec {
  final Map<String, double> weights;
  final double norm;

  const _SparseVec(this.weights, this.norm);

  factory _SparseVec.fromTokensAndNgrams(String raw) {
    final map = <String, double>{};
    void add(String key, double w) => map[key] = (map[key] ?? 0) + w;

    for (final token in SemanticTextEngine._tokens(raw)) {
      if (token.length < 2) continue;
      if (SemanticTextEngine._commonStopWords.contains(token)) continue;
      add('w:$token', 2.4);

      final stem = SemanticTextEngine._stemIndonesianToken(token);
      if (stem != token && stem.length >= 3) {
        add('w:$stem', 2.0);
      }

      final padded = '^$token\$';
      for (var i = 0; i <= padded.length - 3; i++) {
        add('g3:${padded.substring(i, i + 3)}', 0.9);
      }
      for (var i = 0; i <= padded.length - 4; i++) {
        add('g4:${padded.substring(i, i + 4)}', 1.15);
      }
    }

    var sumSq = 0.0;
    for (final v in map.values) {
      sumSq += v * v;
    }
    return _SparseVec(map, sumSq > 0 ? math.sqrt(sumSq) : 0.0);
  }

  double cosine(_SparseVec other) {
    if (norm == 0 || other.norm == 0) return 0.0;
    final smaller = weights.length <= other.weights.length
        ? weights
        : other.weights;
    final larger = identical(smaller, weights) ? other.weights : weights;
    var dot = 0.0;
    smaller.forEach((k, v) {
      final w = larger[k];
      if (w != null) dot += v * w;
    });
    return dot / (norm * other.norm);
  }
}

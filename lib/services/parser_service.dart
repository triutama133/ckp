import 'dart:async';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/cashflow_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/builtin_categories.dart';
import 'package:catatan_keuangan_pintar/services/category_catalog.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/fx_service.dart';
import 'package:uuid/uuid.dart';
import 'dart:convert';
import 'package:flutter/services.dart' show rootBundle;
import 'package:catatan_keuangan_pintar/services/fasttext_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_utils.dart';
import 'package:catatan_keuangan_pintar/services/semantic_text_engine.dart';
import 'package:catatan_keuangan_pintar/services/typo_fix.dart';

class ParsedTransaction {
  final double amount;
  final String? currency;
  final String? category;
  final String? description;
  final DateTime? date;
  final bool isIncome;
  final String type; // 'income', 'expense', 'saving'
  final String scope; // 'personal' | 'shared'
  final String? accountId; // Account ID for the transaction
  final String? accountName; // Account name mentioned in text
  final String? goalId; // Goal ID for the transaction
  final String? goalName; // Goal name mentioned in text
  final String? groupId; // Group ID for group transactions

  /// "patungan 4 orang 200rb": the total was shared between this many people.
  /// The chat asks whether to record the whole bill or only the person's part.
  final int? splitCount;

  /// "dibayarin temen makan 50rb": somebody else paid, so it did not cost the
  /// person anything. The chat asks whether to record it anyway.
  final bool paidByOther;

  /// Set once a foreign amount was turned into the main currency: [amount] is
  /// then already in the main currency and this keeps what was written.
  final FxConversion? fx;

  ParsedTransaction({
    required this.amount,
    this.currency,
    this.category,
    this.description,
    this.date,
    this.isIncome = false,
    this.type = 'expense',
    this.scope = 'personal',
    this.accountId,
    this.accountName,
    this.goalId,
    this.goalName,
    this.groupId,
    this.splitCount,
    this.paidByOther = false,
    this.fx,
  });

  ParsedTransaction copyWith({
    double? amount,
    String? currency,
    FxConversion? fx,
    String? category,
    String? description,
    DateTime? date,
    bool? isIncome,
    String? type,
    String? accountId,
    String? accountName,
  }) {
    // A different amount (my part of a bill) scales what was written with it.
    final oldFx = this.fx;
    final scaled =
        (fx == null && oldFx != null && amount != null && this.amount > 0)
        ? FxConversion(
            fromAmount: oldFx.fromAmount * amount / this.amount,
            fromCurrency: oldFx.fromCurrency,
            toAmount: amount,
            toCurrency: oldFx.toCurrency,
            rate: oldFx.rate,
            approximate: oldFx.approximate,
          )
        : null;
    return ParsedTransaction(
      amount: amount ?? this.amount,
      currency: currency ?? this.currency,
      fx: fx ?? scaled ?? this.fx,
      category: category ?? this.category,
      description: description ?? this.description,
      date: date ?? this.date,
      isIncome: isIncome ?? this.isIncome,
      type: type ?? this.type,
      scope: scope,
      accountId: accountId ?? this.accountId,
      accountName: accountName ?? this.accountName,
      goalId: goalId,
      goalName: goalName,
      groupId: groupId,
      splitCount: splitCount,
      paidByOther: paidByOther,
    );
  }
}

class _SharedBatchContext {
  final String items;
  final String? account;
  final bool? income;
  _SharedBatchContext({required this.items, this.account, this.income});
}

class ParserService {
  ParserService._privateConstructor();
  static final ParserService instance = ParserService._privateConstructor();

  // cache for user-defined categories loaded from DB
  List<Category> _customCategoriesCache = [];
  bool _customLoaded = false;

  Future<void> reloadCustomCategories() async {
    try {
      _customCategoriesCache = await DBService.instance.getCategories();
      _customLoaded = true;
    } catch (_) {
      _customCategoriesCache = [];
      _customLoaded = true;
    }
  }

  // Attempt to find or create a group based on text hints.
  Future<String?> _getOrCreateGroupForText(String text) async {
    final lower = text.toLowerCase();
    // simple hint words to form a group name
    final hintWords = [
      'keluarga',
      'teman',
      'rumah',
      'kantor',
      'rt',
      'rumah tangga',
      'teman kantor',
      'keluarga besar',
      'tetangga',
    ];
    String? hint;
    for (final w in hintWords) {
      if (lower.contains(w)) {
        hint = w;
        break;
      }
    }

    final baseName = hint != null
        ? 'Bersama ${hint[0].toUpperCase()}${hint.substring(1)}'
        : 'Grup Bersama';

    // check existing groups for similar name
    final groups = await DBService.instance.getGroups();
    for (final g in groups) {
      if (g.name.toLowerCase() == baseName.toLowerCase() ||
          g.name.toLowerCase().contains(baseName.toLowerCase())) {
        return g.id;
      }
    }

    // create new group
    final id = const Uuid().v4();
    final newGroup = Group(
      id: id,
      name: baseName,
      description: null,
      icon: null,
      createdAt: DateTime.now(),
      createdBy: AuthService.instance.userId,
    );
    await DBService.instance.insertGroup(newGroup);

    // CRITICAL: Insert creator as owner member
    final ownerMember = GroupMember(
      id: 'gm_${id}_${AuthService.instance.userId}',
      groupId: id,
      userId: AuthService.instance.userId,
      role: 'owner',
      status: 'accepted',
      joinedAt: DateTime.now(),
    );
    await DBService.instance.insertGroupMember(ownerMember);

    return id;
  }

  // use BUILTIN_CATEGORIES from builtin_categories.dart
  final List<Map<String, Object>> _categoryMap = BUILTIN_CATEGORIES;

  String? _matchCategoryByName(String input) {
    final needle = input.toLowerCase().trim();
    if (needle.isEmpty) return null;
    for (final cat in _customCategoriesCache) {
      final name = cat.name.toLowerCase();
      if (name == needle) return cat.name;
      // allow partial matches: user typed subset or category contains the phrase
      if (name.contains(needle) || needle.contains(name)) return cat.name;
    }
    for (final entry in _categoryMap) {
      final name = (entry['category'] as String).toLowerCase();
      if (name == needle) return entry['category'] as String;
    }
    return null;
  }

  // Enhanced merchant/brand detection for better categorization
  final Map<String, String> _merchantCategoryMap = {
    // Food & Beverage
    'mcd': 'Makanan & Minuman',
    'mcdonald': 'Makanan & Minuman',
    'kfc': 'Makanan & Minuman',
    'starbucks': 'Makanan & Minuman',
    'indomaret': 'Belanja',
    'alfamart': 'Belanja',
    'tokopedia': 'Belanja Online',
    'shopee': 'Belanja Online',
    'shopeefood': 'Makanan & Minuman',
    'shopee food': 'Makanan & Minuman',
    'lazada': 'Belanja Online',
    'blibli': 'Belanja Online',
    'grab': 'Transport',
    'gojek': 'Transport',
    'pertamina': 'Bensin',
    'shell': 'Bensin',
    'pln': 'Listrik',
    'listrik': 'Listrik',
    'pdam': 'PDAM (AIR)',
    'air': 'PDAM (AIR)',
    'telkom': 'Internet & Pulsa',
    'indihome': 'Internet & Pulsa',
    'xl': 'Internet & Pulsa',
    'telkomsel': 'Internet & Pulsa',
    'by.u': 'Internet & Pulsa',
    'netflix': 'Hiburan',
    'spotify': 'Hiburan',
    'disney': 'Hiburan',
    'cinema': 'Hiburan',
    'cgv': 'Hiburan',
    'xxi': 'Hiburan',
    'apotik': 'Kesehatan',
    'farmasi': 'Kesehatan',
    'kimia farma': 'Kesehatan',
    'guardian': 'Kesehatan',
    'watsons': 'Kesehatan',
    'rumah sakit': 'Kesehatan',
    'rs': 'Kesehatan',
    'klinik': 'Kesehatan',
  };

  Map<String, String>? _merchantMapFromAsset;
  bool _merchantLoaded = false;

  Future<void> _loadMerchantMap() async {
    if (_merchantLoaded) return;
    _merchantLoaded = true;
    try {
      final raw = await rootBundle.loadString('assets/data/merchants.json');
      final data = json.decode(raw) as Map<String, dynamic>;
      _merchantMapFromAsset = data.map(
        (k, v) => MapEntry(k.toLowerCase(), v.toString()),
      );
    } catch (e) {
      // ignore: not critical
      _merchantMapFromAsset = null;
    }
  }

  Map<String, String> get _activeMerchantMap {
    if (_merchantMapFromAsset != null)
      return {..._merchantCategoryMap, ...?_merchantMapFromAsset};
    return _merchantCategoryMap;
  }

  double _similarity(String a, String b) => similarity(a, b);

  double? _parseAmount(String text) => parseAmount(text);

  /// The words of an entry that describe it, without the amount, the date or
  /// the account ("gas 30 yesterday" -> "gas"). It is what gets stored as the
  /// note, so repeats ("makan siang 25rb", "makan siang 30rb") group together
  /// in quick-repeat and read cleanly in History. Falls back to the original
  /// text when nothing is left.
  static String noteFrom(String text, {double? amount, String? accountName}) {
    var s = ' $text ';
    String strip(String pattern) {
      s = s.replaceAll(RegExp(pattern, caseSensitive: false), ' ');
      return s;
    }

    // Account clause: "pakai bca", "using visa", "via gopay".
    if (accountName != null && accountName.trim().isNotEmpty) {
      // The account is stored as "Bank Jago" but was typed "jago" (or "bank
      // jago"): drop the clause whichever way it was written.
      final words = accountName
          .trim()
          .split(RegExp(r'\s+'))
          .where((w) => w.length >= 2)
          .toList();
      final names = <String>{
        accountName.trim(),
        if (words.length > 1) ...words.where((w) => w.toLowerCase() != 'bank'),
      };
      for (final name in names) {
        strip(
          r'\b(?:pakai|pake|via|using|with|dari|from|lewat|di|at)\s+(?:bank\s+)?' +
              RegExp.escape(name) +
              r'\b',
        );
      }
    }
    // Dates.
    strip(
      r'\b(?:hari\s+ini|kemarin(?:\s+lusa)?|lusa|tadi(?:\s+(?:pagi|siang|sore|malam))?|barusan|today|yesterday|tomorrow|last\s+night|just\s+now)\b',
    );
    strip(
      r'(?<![a-z0-9])(?:\d{1,3}\s*|an?\s+|se)(?:hari|minggu|bulan|days?|weeks?|months?)\s+(?:yang\s+)?(?:lalu|ago)\b',
    );
    strip(r'\b(?:tgl|tanggal|on\s+the)\s+\d{1,2}(?:st|nd|rd|th)?\b');
    strip(r'\bsemalam\b');
    strip(
      r'\b(?:last|next|this)\s+(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b',
    );
    strip(dateExpressionRegex.pattern);
    // Amounts written in words or slang: "sepuluh ribu", "setengah juta",
    // "goceng", and million + thousand together ("1jt500", "1jt 500rb").
    strip(
      r'\b\d+(?:[.,]\d+)?\s*(?:jt|juta)\s*\d{1,3}(?:\s*(?:rb|ribu|k))?(?![a-z\d])',
    );
    strip(
      r'\b(?:(?:\d+|satu|dua|tiga|empat|lima|enam|tujuh|delapan|sembilan|sepuluh)\s+)?setengah\s+(?:juta|jt|ribu|rb)\b',
    );
    for (var i = 0; i < 3; i++) {
      strip(
        // Not after a digit: "10 juta" is the amount's own suffix, handled
        // with the digits below.
        r'(?<![\d.,]\s*)\b(?:(?:satu|dua|tiga|empat|lima|enam|tujuh|delapan|sembilan|sepuluh|sebelas|belas|puluh|ratus|seratus)\s+)*(?:ribu|juta|miliar|milyar)\b',
      );
    }
    strip(
      r'\b(?:seribu|sejuta|semiliar|seceng|goceng|ceban|gocap|goban|cepek)\b',
    );
    // Amounts: currency-marked, suffixed (25rb, 1,5jt, 3k), multipliers (2x).
    strip(
      r'(?:rp\.?|idr|usd|us\$|\$|€|£)\s*\d[\d.,]*\s*(?:rb|ribu|k|jt|juta|m)?(?![a-z])',
    );
    strip(
      r'\b\d[\d.,]*\s*(?:(?:rb|ribu|jt|juta)an|(?:rb|ribu|thousand|k|jt|juta|million|billion|rupiah|perak|dollars?|bucks)\b)(?:\s*-?an\b)?',
    );
    final hasMultiplier = RegExp(
      r'\b\d+\s*x\b|\bx\s*\d+\b',
      caseSensitive: false,
    ).hasMatch(s);
    strip(r'\b\d+\s*x\b|\bx\s*\d+\b');
    // A bare number that is the amount itself.
    if (hasMultiplier) {
      s = s.replaceAll(RegExp(r'(?<![\w.,])\d[\d.,]*(?![\w])'), ' ');
    } else if (amount != null) {
      s = s.replaceAllMapped(
        RegExp(r'(?<![\w.,])\d[\d.,]*(?![\w])(?:\s*-an\b|\s+an\b)?'),
        (m) {
          final v = parseAmount(
            m.group(0)!.replaceFirst(RegExp(r'\s*-?an$'), ''),
          );
          return (v != null && (v - amount).abs() < 0.005) ? ' ' : m.group(0)!;
        },
      );
    }
    // "@20rb" leaves its "@", "per gelas" says nothing about the item, and
    // "habis"/"abis" only says it is spent.
    strip(r'(?<=\s)@(?=\s)');
    strip(
      r'\bper\s+(?:gelas|porsi|buah|biji|pcs|item|botol|bungkus|orang|piring|potong|cup|each|piece)\b',
    );
    s = s.replaceFirst(
      RegExp(r'^\s*(?:habis|abis|udah|sudah|barusan)\s+', caseSensitive: false),
      ' ',
    );
    // Leftover separators from a list: "beli kopi .", "- baju".
    s = s.replaceAll(RegExp(r'\s+[.,;:!?]+(?=\s|$)'), ' ');
    s = s.replaceAll(RegExp(r'^[\s.,;:!?\-–•*]+|[\s.,;:!?\-–]+$'), '');
    s = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    // Dangling connectors left behind: "kopi di", "lunch at".
    s = s
        .replaceAll(
          RegExp(
            r'^(?:di|at|for|buat|untuk|sebesar|sebanyak|of)\s+|\s+(?:di|at|for|buat|untuk|sebesar|sebanyak|of|ke|to|from|dari)$',
            caseSensitive: false,
          ),
          '',
        )
        .trim();
    return s.isEmpty ? text.trim() : s;
  }

  /// A day named in the text ("kemarin", "3 hari lalu") keeps the current time
  /// of day, so the entry does not land at 00:00 in History.
  DateTime? _parseDate(String text) {
    final d = parseDate(text);
    if (d == null || d.hour != 0 || d.minute != 0 || d.second != 0) return d;
    final now = DateTime.now();
    return DateTime(d.year, d.month, d.day, now.hour, now.minute);
  }

  Future<ParsedTransaction?> parseText(
    String text, {
    String? groupId,

    /// With one real account, an entry that names none goes to it. A list
    /// that names one account for all its entries turns this off, so that
    /// account wins over the default.
    bool useDefaultAccount = true,
  }) async {
    final first = await _parseTextCore(
      text,
      groupId: groupId,
      useDefaultAccount: useDefaultAccount,
    );
    // Nothing recognised: maybe the words were typed too fast ("mkan siang",
    // "gjian 5jt"). Read the repaired text, and keep it only if it explains
    // more than the original did.
    if (first != null && first.category != null) return first;
    final fixed = fixTypos(text, _typoVocabulary());
    if (fixed == null) return first;
    final second = await _parseTextCore(
      fixed,
      groupId: groupId,
      useDefaultAccount: useDefaultAccount,
    );
    if (second != null &&
        second.category != null &&
        (first == null ||
            second.amount == first.amount ||
            second.isIncome != first.isIncome)) {
      return second;
    }
    return first;
  }

  Set<String>? _typoVocabularyCache;

  /// The words the parser understands, for repairing typos of them.
  Set<String> _typoVocabulary() {
    final cached = _typoVocabularyCache;
    if (cached != null) return cached;
    final words = <String>{
      for (final entry in BUILTIN_CATEGORIES)
        for (final phrase in (entry['keywords'] as List).cast<String>())
          for (final w in phrase.toLowerCase().split(RegExp(r'[^a-z]+')))
            if (w.length >= 4) w,
      'makan',
      'minum',
      'bensin',
      'belanja',
      'gajian',
      'jajan',
      'parkir',
      'sarapan',
      'tagihan',
      'cicilan',
      'transfer',
      'nabung',
      'tabung',
      'bonus',
      'listrik',
      'pulsa',
      'langganan',
      'ongkos',
      'sewa',
    };
    return _typoVocabularyCache = words;
  }

  Future<ParsedTransaction?> _parseTextCore(
    String text, {
    String? groupId,
    bool useDefaultAccount = true,
  }) async {
    // Enhanced rule-based parsing with merchant detection and Indonesian number format
    try {
      final lower = text.toLowerCase();
      final parsedDate = _parseDate(text);

      // detect income keywords
      final incomeKeywords = [
        'dapat',
        'terima',
        'bonus',
        'gaji',
        'masuk',
        'menerima',
        'terima uang',
        'gajian',
        'honorarium',
        'upah',
        'penghasilan',
        'komisi',
        'dividen',
        'refund',
        'cashback',
        'hasil jualan',
        'dari jualan',
        'penjualan',
        'jualan',
        'omset',
        'pendapatan',
        'pemasukan',
        'income',
        'jual',
        'terjual',
        'dikasih',
        'dikasi',
        'cair',
        'bunga',
        'bunga bank',
        'bunga tabungan',
        'bunga deposito',
        'kupon',
        'imbal hasil',
        'got paid',
        'uang masuk',
        'salary',
        'paycheck',
        'freelance',
        'received',
        'earned',
        'allowance',
        'reimbursement',
      ];
      final expenseKeywords = [
        'beli',
        'bayar',
        'makan',
        'bensin',
        'roti',
        'sembako',
        'pakai',
        'keluar',
        'belanja',
        'transfer',
        'kirim',
        'top up',
        'isi ulang',
        'langganan',
        'keluar uang',
        'pengeluaran',
        'bought',
        'buy',
        'paid',
        'pay',
        'spent',
        'spend',
        'lunch',
        'dinner',
        'breakfast',
        'coffee',
        'uber',
        'groceries',
        'rent',
        'subscription',
      ];
      final savingKeywords = [
        'tabungan',
        'dana darurat',
        'savings',
        'tabung',
        'simpan',
        'setor',
        'menabung',
        'nabung',
        'save',
        'saving',
        'emergency fund',
      ];
      final investmentKeywords = [
        'investasi',
        'reksadana',
        'saham',
        'obligasi',
        'deposito',
        'emas',
        'antam',
        'logam mulia',
        'invest',
        'emas',
        'antam',
        'gold',
        'stocks',
        'etf',
        'crypto',
        'bonds',
      ];

      // Indonesian words take prefixes ("diterima", "mendapatkan", "pembayaran"),
      // so they match anywhere in the text. The English words are short and sit
      // inside other words ("pay" in "payung", "rent" in "parent"), so they
      // must match as whole words.
      const englishKeywords = {
        'jual',
        'cair',
        'got paid',
        'salary',
        'paycheck',
        'freelance',
        'received',
        'earned',
        'allowance',
        'reimbursement',
        'bought',
        'buy',
        'paid',
        'pay',
        'spent',
        'spend',
        'lunch',
        'dinner',
        'breakfast',
        'coffee',
        'uber',
        'groceries',
        'rent',
        'subscription',
        'save',
        'saving',
        'emergency fund',
        'invest',
        'emas',
        'antam',
        'gold',
        'stocks',
        'etf',
        'crypto',
        'bonds',
      };
      final lowerNoGotPaid = lower.replaceAll(
        RegExp(r'\b(?:got|get|getting)\s+paid\b'),
        '',
      );
      bool matchesKeywordList(List<String> keys, {String? source}) {
        final target = source ?? lower;
        return keys.any((k) {
          if (englishKeywords.contains(k)) {
            return RegExp(r'\b' + RegExp.escape(k) + r'\b').hasMatch(target);
          }
          return target.contains(k);
        });
      }

      bool likelyIncome = matchesKeywordList(incomeKeywords);
      // "transfer", "kirim", "pakai" and "keluar" also appear in income
      // sentences ("dapat transferan dari ibu"), so on their own they must not
      // outvote a clear income word like "dapat" or "terima".
      const weakExpenseWords = {
        'transfer',
        'kirim',
        'pakai',
        'keluar',
        'keluar uang',
      };
      final likelyExpenseStrong = matchesKeywordList([
        for (final k in expenseKeywords)
          if (!weakExpenseWords.contains(k)) k,
      ], source: lowerNoGotPaid);
      bool likelySaving = matchesKeywordList(savingKeywords);
      final isSellingAsset = RegExp(
        r'\b(?:jual|terjual|penjualan|gadai|sell|sold)\b',
      ).hasMatch(lower);
      final isInvestmentIncome =
          !likelyExpenseStrong &&
          RegExp(
            r'\b(?:bunga|dividen|kupon|imbal\s+hasil|profit|cair|pencairan)\b',
          ).hasMatch(lower);
      if (isInvestmentIncome) {
        likelyIncome = true;
      }
      // "ditransfer ibu 500rb", "dikirimin budi 200rb": someone sent money to
      // me. "ditransfer ke ibu" is the other way round, so it stays an expense.
      if (RegExp(
        r'\b(?:ditransfer(?:in)?|dikirim(?:in)?|transferan|kiriman)\s+(?!ke\b|ka\b|buat\b|untuk\b|to\b)[a-z]',
      ).hasMatch(lower)) {
        likelyIncome = true;
      }
      bool likelyInvestment =
          matchesKeywordList(investmentKeywords) &&
          !isInvestmentIncome &&
          !isSellingAsset;

      // Account detection variables
      String? accountName;
      String? accountId;

      // Goal detection variables
      String? goalName;
      String? goalId;

      // Use enhanced amount parser
      // "baju 250rb diskon 20%" is paid at the discounted price; the note
      // keeps only the item.
      final discount = splitDiscount(text);
      final amount = discount.paid ?? _parseAmount(text);
      final noteText = discount.paid != null
          ? discount.textWithoutDiscount
          : text;
      final noteAmount = discount.paid != null ? discount.listPrice : amount;
      if (amount != null && amount > 0) {
        // Check merchant/brand detection first (asset-backed merchant map if present)
        await _loadMerchantMap();
        final activeMerchantMap = _activeMerchantMap;
        String? foundCategory;
        String finalType = likelyInvestment
            ? 'investment'
            : (likelySaving ? 'saving' : 'expense');

        // A bank or e-wallet named in the sentence says WHERE the money went
        // ("makan siang pakai BRI"), not WHAT it was for, so it must not pick
        // the category. It is only the last resort when nothing else fits.
        const paymentNames = {
          'gopay',
          'ovo',
          'dana',
          'shopeepay',
          'linkaja',
          'sakuku',
          'jenius',
          'jago',
          'bca',
          'bri',
          'bni',
          'mandiri',
          'cimb',
          'danamon',
          'permata',
          'panin',
          'uob',
          'ocbc',
          'dbs',
          'hsbc',
          'maybank',
          'paypal',
        };
        String? paymentCategory;
        // Longest name first, so "shopeefood" wins over "shopee".
        final merchantEntries = activeMerchantMap.entries.toList()
          ..sort((a, b) => b.key.length.compareTo(a.key.length));
        for (final entry in merchantEntries) {
          // Short brand names ("air", "xl", "pln") also sit inside ordinary
          // words ("cair", "excel"), so they must match as whole words.
          final key = entry.key;
          final hit = key.length <= 3
              ? RegExp(r'\b' + RegExp.escape(key) + r'\b').hasMatch(lower)
              : (paymentNames.contains(key)
                    ? RegExp(r'\b' + RegExp.escape(key) + r'\b').hasMatch(lower)
                    : lower.contains(key));
          if (hit && paymentNames.contains(key)) {
            paymentCategory ??= entry.value;
            continue;
          }
          if (hit) {
            foundCategory = entry.value;
            finalType = 'expense'; // merchants typically indicate expenses
            break;
          }
        }

        // fuzzy merchant detection: if no exact substring match, try similarity
        if (foundCategory == null) {
          double bestScore = 0.0;
          String? bestCat;
          for (final entry in activeMerchantMap.entries) {
            final key = entry.key;
            final score = _similarity(lower, key);
            if (score > bestScore) {
              bestScore = score;
              bestCat = entry.value;
            }
          }
          if (bestScore >= 0.7 && bestCat != null) {
            foundCategory = bestCat;
            finalType = 'expense';
          }
        }

        // Enhanced category detection with better keyword recognition and context understanding
        if (foundCategory == null) {
          // First, check for explicit category mentions with better patterns
          final explicitPatterns = [
            RegExp(r'kategori\s*[:=]?\s*([a-zA-Z\s]+)', caseSensitive: false),
            RegExp(r'jenis\s*[:=]?\s*([a-zA-Z\s]+)', caseSensitive: false),
            RegExp(r'type\s*[:=]?\s*([a-zA-Z\s]+)', caseSensitive: false),
          ];

          for (final pattern in explicitPatterns) {
            final match = pattern.firstMatch(lower);
            if (match != null) {
              final raw = match.group(1)?.trim();
              if (raw != null) {
                final matched = _matchCategoryByName(raw);
                if (matched != null) {
                  foundCategory = matched;
                  break;
                }
              }
            }
          }

          // Ensure custom categories are loaded
          if (!_customLoaded) {
            await reloadCustomCategories();
          }

          // Get all available categories (personal + group if in group context)
          List<Category> availableCategories = [];
          try {
            availableCategories = await DBService.instance.getCategories(
              groupId: groupId,
              includePersonal: true,
              includeGroup: groupId != null,
            );
          } catch (_) {
            availableCategories = [];
          }

          // If no explicit category, use intelligent keyword matching
          if (foundCategory == null) {
            // A word like "motor" or "rumah" names a savings goal only when the
            // sentence is about saving; in "bensin motor" it is just context.
            double typeBias(String t) {
              if (t == 'saving' && !likelySaving) return 0.5;
              if (t == 'investment' && !likelyInvestment) return 0.5;
              return 1.0;
            }

            // Enhanced keyword scoring system
            Map<String, double> categoryScores = {};
            final categoryTypes = <String, String>{};

            // Check custom categories first (personal + group)
            if (availableCategories.isNotEmpty) {
              for (final cat in availableCategories) {
                final kwStr = (cat.keywords ?? '').toLowerCase();
                if (kwStr.isEmpty) continue;
                // A built-in category is also stored as a row, with its own
                // keywords; those are scored below, so count them only once.
                final builtIn = cat.id.startsWith('builtin_')
                    ? {
                        for (final e in _categoryMap)
                          if (e['category'] == cat.name)
                            ...(e['keywords'] as List).cast<String>(),
                      }
                    : const <String>{};
                final kws = kwStr
                    .split(',')
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty && !builtIn.contains(s));
                double score = 0.0;

                for (final kw in kws) {
                  if (CategoryCatalog.keywordHit(lower, kw)) {
                    // Exact match gets higher score
                    score += 1.0;
                    // Bonus for longer keywords (more specific)
                    if (kw.length > 3) score += 0.5;
                    // The same bonuses a built-in keyword gets, plus a little
                    // more: a phrase the person typed themselves ("pakan
                    // burung") must win over a built-in with a similar phrase.
                    if (kw.contains(' ')) score += 0.5;
                    if (kw.length > 4) score += 0.3;
                    if (lower.split(' ').contains(kw)) score += 0.2;
                    score += 0.5;
                  } else {
                    // Fuzzy match for partial matches
                    final similarity = _similarity(lower, kw);
                    if (similarity > 0.7) {
                      score += similarity * 0.8;
                    }
                  }
                }

                score *= typeBias(cat.type);
                if (score > 0) {
                  categoryScores[cat.name] =
                      (categoryScores[cat.name] ?? 0) + score;
                  categoryTypes[cat.name] = cat.type;
                }
              }
            }

            // "gas" is cooking gas (a bill) in Indonesian but petrol in
            // English, so let the app language decide, unless the sentence
            // names LPG itself.
            final gasIsFuel =
                LocaleService.instance.isEnglish &&
                !RegExp(
                  r'\b(elpiji|lpg|tabung|3\s?kg|melon|stove|cooking)\b',
                ).hasMatch(lower);

            // Check built-in categories with enhanced scoring
            for (final entry in _categoryMap) {
              final keywords = [
                ...(entry['keywords'] as List).cast<String>(),
                if (gasIsFuel && entry['category'] == 'Fuel') 'gas',
              ];
              double score = 0.0;

              for (final kw in keywords) {
                if (gasIsFuel && kw == 'gas' && entry['category'] == 'Bills') {
                  continue;
                }
                if (CategoryCatalog.keywordHit(lower, kw)) {
                  score += 1.0;
                  // A phrase ("dana darurat") says more than one word.
                  if (kw.contains(' ')) score += 0.5;
                  // Context bonuses
                  if (kw.length > 4)
                    score += 0.3; // Longer keywords more specific
                  if (lower.split(' ').contains(kw))
                    score += 0.2; // Whole word match
                } else {
                  // Fuzzy matching for typos or variations
                  final similarity = _similarity(lower, kw);
                  if (similarity > 0.75) {
                    score += similarity * 0.6;
                  }
                }
              }

              score *= typeBias(entry['type'] as String);
              if (score > 0) {
                final catName = entry['category'] as String;
                categoryScores[catName] =
                    (categoryScores[catName] ?? 0) + score;
                categoryTypes[catName] = entry['type'] as String;
              }
            }

            // Select the highest scoring category
            if (categoryScores.isNotEmpty) {
              var bestCategory = categoryScores.entries.reduce(
                (a, b) => a.value > b.value ? a : b,
              );
              if (bestCategory.value >= 0.8) {
                // Minimum confidence threshold
                foundCategory = bestCategory.key;
                // The type comes from the category that won, not from any
                // category that merely matched a word ("motor" in
                // "bensin motor" must not turn a fuel expense into saving).
                final won = categoryTypes[foundCategory];
                if (won == 'income') {
                  finalType = 'income';
                } else if (won == 'investment') {
                  finalType = isInvestmentIncome
                      ? 'income'
                      : (isSellingAsset ? 'income' : 'investment');
                } else if (won == 'saving') {
                  // A saving category (Motor, Haji...) only means "saving up"
                  // when the sentence says so; "bayar cicilan motor" is a
                  // plain expense.
                  final spending = RegExp(
                    r'\b(bayar|beli|cicil\w*|service|servis|isi|ganti|perbaiki|pajak|sewa|bensin|parkir)\b',
                  ).hasMatch(lower);
                  if (likelySaving || !spending) finalType = 'saving';
                }
              }
            }
          }
        }

        // Enhanced context-aware category detection for common Indonesian patterns
        if (foundCategory == null) {
          // Food and beverage patterns
          if (lower.contains('makan') ||
              lower.contains('food') ||
              lower.contains('kuliner')) {
            if (lower.contains('restoran') ||
                lower.contains('cafe') ||
                lower.contains('warung') ||
                lower.contains('rumah makan')) {
              foundCategory = 'Makanan & Minuman';
            } else if (lower.contains('gorengan') ||
                lower.contains('bakso') ||
                lower.contains('mie') ||
                lower.contains('nasi')) {
              foundCategory = 'Makanan & Minuman';
            }
          }

          // Transportation patterns
          if (lower.contains('transport') ||
              lower.contains('bensin') ||
              lower.contains('pertalite') ||
              lower.contains('pertamax')) {
            foundCategory = 'Transportasi';
          } else if (lower.contains('ojek') ||
              lower.contains('grab') ||
              lower.contains('gojek') ||
              lower.contains('taksi')) {
            foundCategory = 'Transportasi';
          }

          // Shopping patterns
          if (lower.contains('belanja') || lower.contains('beli')) {
            if (lower.contains('online') ||
                lower.contains('tokopedia') ||
                lower.contains('shopee') ||
                lower.contains('lazada')) {
              foundCategory = 'Belanja Online';
            } else if (lower.contains('sembako') ||
                lower.contains('kebutuhan rumah') ||
                lower.contains('supermarket')) {
              foundCategory = 'Belanja';
            }
          }

          // Utilities patterns
          if (lower.contains('listrik') ||
              lower.contains('pln') ||
              lower.contains('token listrik')) {
            foundCategory = 'Utilitas';
          } else if (lower.contains('air') ||
              lower.contains('pdam') ||
              lower.contains('air bersih')) {
            foundCategory = 'Utilitas';
          } else if (lower.contains('internet') ||
              lower.contains('wifi') ||
              lower.contains('paket data')) {
            foundCategory = 'Internet & Pulsa';
          } else if (lower.contains('pulsa') ||
              // "top up ovo" fills a wallet; only a bare "top up" is a phone top-up.
              (RegExp(r'\btop\s*up\b').hasMatch(lower) &&
                  !RegExp(
                    r'\b(?:gopay|ovo|dana|shopeepay|shopee\s*pay|linkaja|link\s*aja|jenius|flip|sakuku|paypal)\b',
                  ).hasMatch(lower)) ||
              lower.contains('isi ulang')) {
            foundCategory = 'Internet & Pulsa';
          }

          // Health patterns
          if (lower.contains('obat') ||
              lower.contains('apotik') ||
              lower.contains('farmasi') ||
              lower.contains('dokter')) {
            foundCategory = 'Kesehatan';
          }

          // Entertainment patterns
          if (lower.contains('bioskop') ||
              lower.contains('nonton') ||
              lower.contains('film') ||
              lower.contains('cgv') ||
              lower.contains('xxi')) {
            foundCategory = 'Hiburan';
          } else if (lower.contains('streaming') ||
              lower.contains('netflix') ||
              lower.contains('spotify') ||
              lower.contains('disney')) {
            foundCategory = 'Hiburan';
          }
        }

        // If still not found, try fuzzy match against custom categories (levenshtein)
        if (foundCategory == null &&
            _customLoaded &&
            _customCategoriesCache.isNotEmpty) {
          double bestScore = 0.0;
          String? bestCat;
          for (final cat in _customCategoriesCache) {
            final score = _similarity(lower, cat.name.toLowerCase());
            if (score > bestScore) {
              bestScore = score;
              bestCat = cat.name;
            }
          }
          if (bestScore >= 0.75 && bestCat != null) {
            foundCategory = bestCat;
            finalType = _customCategoriesCache
                .firstWhere((c) => c.name == bestCat)
                .type;
          }
        }

        // Level 2 on-device semantic inference for unseen product/merchant terms.
        // Two cautions, found by comparing it with the rules on 57 phrases:
        // - a giving verb ("ngasih ibu 100rb") says nothing about what the money
        //   was for, and "ibu" alone would suggest Kids & Family: the chat asks;
        // - a payment category the rules already found ("topup gopay" is
        //   E-Wallet) is only replaced by a very sure guess.
        final givesToPerson = RegExp(
          r'\b(?:ngasih|ngasi|kasih|memberi|ngirim|kirim|transfer|nitip)\b',
        ).hasMatch(lower);
        if (foundCategory == null && !givesToPerson) {
          final semCat = SemanticTextEngine.instance.predictCategory(
            text,
            preferredType: finalType,
            customCategories: _customLoaded ? _customCategoriesCache : const [],
          );
          if (semCat != null &&
              semCat.category != 'Other' &&
              (paymentCategory == null || semCat.score >= 0.85)) {
            foundCategory = semCat.category;
          }
        }

        // As a last resort, try FastText model if available to predict label
        if (foundCategory == null) {
          try {
            final hasModel = await FastTextService.instance.isModelPresent();
            if (hasModel) {
              final preds = await FastTextService.instance.predict(text, k: 3);
              if (preds.isNotEmpty) {
                for (final p in preds) {
                  final label = (p['label'] as String?) ?? '';
                  final score = (p['score'] as num?)?.toDouble() ?? 0.0;
                  final labelClean = label
                      .replaceAll('__label__', '')
                      .replaceAll('label__', '')
                      .trim();
                  const intentLabels = {'create', 'delete', 'summary', 'query'};
                  if (score >= 0.4 &&
                      labelClean.isNotEmpty &&
                      !intentLabels.contains(labelClean.toLowerCase())) {
                    // map predicted label to category if it matches our built-in map
                    final lookup = _categoryMap.firstWhere(
                      (e) =>
                          (e['category'] as String).toLowerCase() ==
                          labelClean.toLowerCase(),
                      orElse: () => {},
                    );
                    if (lookup.isNotEmpty) {
                      foundCategory = lookup['category'] as String;
                      finalType = lookup['type'] as String;
                      break;
                    } else {
                      // if label itself looks like a category name, accept it
                      foundCategory =
                          labelClean[0].toUpperCase() + labelClean.substring(1);
                      finalType = 'expense';
                      break;
                    }
                  }
                }
              }
            }
          } catch (e) {
            // ignore model errors, not critical
          }
        }

        // CRITICAL: If goalId detected, DON'T override to 'saving' type!
        // Goal transactions should use 'income' (deposit) or 'expense' (withdrawal)
        // Only set type='saving' if it's NOT a goal transaction
        if (goalId == null) {
          // If the user explicitly indicates the source is savings (paid from savings),
          // treat this transaction as type 'saving' (reduces saving) rather than expense from income.
          final usedSavingPhrases = [
            'dari tabungan',
            'pakai tabungan',
            'ambil dari tabungan',
            'dari simpanan',
            'pakai simpanan',
            'tabungan',
            'tabung',
            'simpan',
            'setor',
            'menabung',
            'tarik dari tabungan',
          ];
          if (usedSavingPhrases.any((p) => lower.contains(p))) {
            finalType = 'saving';
          }
          if (likelyInvestment) {
            finalType = 'investment';
          }
          if (isInvestmentIncome && likelyIncome) {
            finalType = 'income';
          }
        } else {
          // Goal transaction: use income/expense based on deposit/withdrawal
          // Will be determined in isIncome logic below
          finalType =
              'income'; // Default to income, will be overridden if withdrawal detected
        }

        // detect shared/personal scope
        final sharedKeywords = [
          'bersama',
          'patungan',
          'split',
          'split bill',
          'share',
          'barengan',
          'bagi',
          'bayar bersama',
          'patungan dengan',
          'bersama-sama',
          'keluarga',
          'teman',
          'bersama teman',
        ];
        final personalKeywords = [
          'pribadi',
          'sendiri',
          'untuk saya',
          'personal',
        ];
        String finalScope = 'personal';
        if (sharedKeywords.any((p) => lower.contains(p))) {
          finalScope = 'shared';
        } else if (personalKeywords.any((p) => lower.contains(p))) {
          finalScope = 'personal';
        }

        // fallback category detection
        String? category;
        if (foundCategory != null) {
          category = foundCategory;
        } else if (finalType == 'investment') {
          category = 'Investasi';
        } else if (finalType == 'saving' || likelySaving) {
          category = 'Tabungan';
        } else if (lower.contains('makan') ||
            lower.contains('beli') ||
            lower.contains('belanja')) {
          category = 'Belanja';
        }

        if (finalType == 'saving' && category == null) {
          category = 'Tabungan';
        }
        if (finalType == 'investment' && category == null) {
          category = 'Investasi';
        }
        // Last resort: nothing else fits, so the bank/wallet name is all we know.
        category ??= paymentCategory;
        // Old/legacy names ("Bensin", "Eating Out", "Utilitas"…) fold into
        // whatever the user already has for the same meaning, or the
        // catalog's own name. Custom and bank/wallet names pass through.
        if (category != null) {
          category = CategoryCatalog.canonicalName(
            category,
            type: finalType,
            existing: _customCategoriesCache.map((c) => c.name),
          );
        }

        // Enhanced account/source detection with better patterns
        final accountPatterns = [
          // Direct patterns: "dari [account]", "pakai [account]", "via [account]"
          // (Loose: only used to pick an account the user already HAS; it
          // never creates one, or "nonton bioskop" would make a bank called
          // "bioskop".)
          RegExp(
            r'\b(?:dari|pakai|gunakan|lewat|via|melalui|dengan|ke|untuk|from|using|with|on|into|paid\s+with)\s+([a-zA-Z0-9\s\.\-\(\)]+?)(?:\s+(?:beli|bayar|transfer|kirim|ke|untuk|\d+)|[\s\.,;!?]|$)',
            caseSensitive: false,
          ),
          // Account type patterns: "rekening [account]", "card [account]", "wallet [account]"
          RegExp(
            r'(?:rekening|kartu|dompet|e-wallet|ewallet|card|wallet|account)\s+([a-zA-Z0-9\s\.\-\(\)]+?)(?:\s+(?:beli|bayar|transfer|kirim|ke|untuk|\d+)|[\s\.,;!?]|$)',
            caseSensitive: false,
          ),
          // Bank patterns: "bank [bank_name]", "[bank_name] bank"
          RegExp(
            r'(?:bank\s+([a-zA-Z0-9\s\.\-\(\)]+?)|\b([a-zA-Z0-9\.\-]+)\s+bank\b)(?:\s+(?:beli|bayar|transfer|kirim|ke|untuk|\d+)|[\s\.,;!?]|$)',
            caseSensitive: false,
          ),
          // Digital wallet & global bank patterns
          RegExp(
            r'\b(gopay|ovo|dana(?!\s+(?:darurat|pendidikan|cadangan|pensiun|haji|umroh|kuliah|sekolah|rumah|liburan))|shopeepay|shopee\s*pay|linkaja|sakuku|jenius|bca|mandiri|bni|bri|cimb|danamon|permata|panin|uob|ocbc|dbs|hsbc|citibank|standard\s*chartered|maybank|chase|amex|visa|mastercard|paypal|venmo|wise|revolut|apple\s*pay|google\s*pay|cash)\b',
            caseSensitive: false,
          ),
        ];

        // Recognised providers first, loose phrases last.
        final orderedAccountPatterns = [
          accountPatterns[3],
          accountPatterns[1],
          accountPatterns[2],
          accountPatterns[0],
        ];
        for (final pattern in orderedAccountPatterns) {
          final isLoose = identical(pattern, accountPatterns[0]);
          final match = pattern.firstMatch(text);
          if (match != null) {
            // Get the captured group (some patterns have multiple groups)
            String? candidate;
            for (int i = 1; i <= match.groupCount; i++) {
              candidate = match.group(i)?.trim();
              if (candidate != null && candidate.isNotEmpty) break;
            }

            if (candidate != null && candidate.length > 1) {
              // Clean up the candidate
              candidate = candidate
                  .replaceAll(RegExp(r'[^\w\s\.\-\(\)]'), '')
                  .trim();
              if (candidate.length > 1) {
                // Check against known accounts (including savings)
                final accounts = await DBService.instance
                    .getAccountsWithSavings(groupId: groupId);
                for (final acc in accounts) {
                  if (acc.name.toLowerCase().contains(
                        candidate.toLowerCase(),
                      ) ||
                      candidate.toLowerCase().contains(
                        acc.name.toLowerCase(),
                      ) ||
                      _similarity(
                            acc.name.toLowerCase(),
                            candidate.toLowerCase(),
                          ) >
                          0.8) {
                    accountName = acc.name;
                    accountId = acc.id;
                    break;
                  }
                }
                if (accountId == null && candidate.isNotEmpty) {
                  if (isLoose) continue; // not an account we know: ignore
                  // Store the mentioned name even if not found in accounts
                  accountName = candidate;
                }
                break;
              }
            }
          }
        }

        // If we have an account name but no accountId, try fuzzy-match existing accounts
        if (accountName != null && (accountId == null || accountId.isEmpty)) {
          try {
            final allAccounts = await DBService.instance.getAccounts();
            double bestScore = 0.0;
            Account? bestAcc;
            for (final acc in allAccounts) {
              final score = _similarity(
                accountName.toLowerCase(),
                acc.name.toLowerCase(),
              );
              if (score > bestScore) {
                bestScore = score;
                bestAcc = acc;
              }
            }
            if (bestScore >= 0.6 && bestAcc != null) {
              accountId = bestAcc.id;
              accountName = bestAcc.name;
            } else {
              // Auto-create a simple account entry to represent this source (avoid data loss)
              final newAccId = 'acc_${const Uuid().v4()}';
              final newAcc = Account(
                id: newAccId,
                name: accountName,
                type: 'bank',
                icon: null,
                balance: 0.0,
                color: null,
                createdAt: DateTime.now(),
                deletedAt: null,
                scope: groupId == null ? 'personal' : 'group',
                groupId: groupId,
              );
              try {
                await DBService.instance.insertAccount(newAcc);
                accountId = newAccId;
              } catch (e) {
                // ignore insertion errors
              }
            }
          } catch (e) {
            // ignore account lookup/create errors
          }
        }

        // Goal detection: "Tabungan [name]", "untuk tabungan [name]", "ke tabungan [name]"
        final goalPatterns = [
          RegExp(
            r'(?:tabungan|nabung|menabung)\s+([a-zA-Z0-9\s\.\-\(\)]+?)(?:\s+(?:dari|pakai|lewat|via|beli|bayar|transfer|kirim|ke|untuk|\d+)|[\s\.,;!?]|$)',
            caseSensitive: false,
          ),
          RegExp(
            r'(?:untuk|ke|dari)\s+(?:tabungan|nabung)\s+([a-zA-Z0-9\s\.\-\(\)]+?)(?:\s+(?:dari|pakai|lewat|via|beli|bayar|transfer|kirim|ke|untuk|\d+)|[\s\.,;!?]|$)',
            caseSensitive: false,
          ),
        ];

        for (final pattern in goalPatterns) {
          final match = pattern.firstMatch(text);
          if (match != null) {
            String? candidate = match.group(1)?.trim();

            if (candidate != null && candidate.length > 1) {
              candidate = candidate
                  .replaceAll(RegExp(r'[^\w\s\.\-\(\)]'), '')
                  .trim();
              if (candidate.length > 1) {
                // Check against existing goals
                final goals = await DBService.instance.getGoals(
                  activeOnly: true,
                  groupId: groupId,
                );
                double bestScore = 0.0;
                Goal? bestGoal;

                for (final goal in goals) {
                  final score = _similarity(
                    goal.name.toLowerCase(),
                    candidate.toLowerCase(),
                  );
                  if (score > bestScore) {
                    bestScore = score;
                    bestGoal = goal;
                  }
                }

                if (bestScore >= 0.6 && bestGoal != null) {
                  goalId = bestGoal.id;
                  goalName = bestGoal.name;
                  break;
                } else {
                  // Store the mentioned name even if not found
                  goalName = candidate;
                }
              }
            }
          }
        }

        // determine isIncome: prefer explicit mapping, otherwise use heuristic
        // Prioritize income detection when clear income keywords are present
        bool isIncome;

        // CRITICAL: For goal transactions, determine deposit vs withdrawal FIRST
        if (goalId != null) {
          // Check for withdrawal keywords - expanded list!
          final withdrawalKeywords = [
            'ambil dari tabungan',
            'tarik dari tabungan',
            'pakai tabungan',
            'dari tabungan',
            'bayar dari tabungan',
            'ambil tabungan',
            'tarik tabungan',
            'bayar pakai tabungan',
            'gunakan tabungan',
            'beli',
            'belanja',
            'bayar',
            'buat',
            'untuk beli',
            'untuk bayar',
          ];
          final isWithdrawal = withdrawalKeywords.any((k) => lower.contains(k));

          if (isWithdrawal) {
            isIncome = false; // Withdrawal from goal
            finalType = 'expense';
          } else {
            isIncome = true; // Deposit to goal
            finalType = 'income';
          }
        } else if (finalType == 'income') {
          isIncome = true;
        } else if (finalType == 'saving' || finalType == 'investment') {
          isIncome = false;
        } else {
          // If we have strong income indicators, classify as income
          // unless there are also strong expense indicators
          isIncome = likelyIncome && !likelyExpenseStrong;
          if (isIncome) {
            finalType = 'income';
          }
        }

        // With a single real account there is nothing to ask: use it.
        if (useDefaultAccount &&
            accountId == null &&
            accountName == null &&
            goalId == null &&
            goalName == null &&
            (finalType == 'expense' || finalType == 'income')) {
          try {
            final real =
                (await DBService.instance.getAccountsWithSavings(
                      groupId: groupId,
                    ))
                    .where(
                      (a) =>
                          a.deletedAt == null &&
                          !DBService.instance.isVirtualUnassignedAccountId(
                            a.id,
                          ) &&
                          !a.id.startsWith('saving_'),
                    )
                    .toList();
            if (real.length == 1) {
              accountId = real.first.id;
              accountName = real.first.name;
            }
          } catch (_) {}
        }

        final detectedCurrency =
            parseCurrencyCode(text) ?? CurrencyService.instance.code;

        // split bill: "patungan 3 orang" + "per orang"/"masing-masing" -> divide amount
        final splitCountMatch = RegExp(
          r'(?:patungan|split)\s*(\d{1,2})\s*(?:orang|org|pax)',
        ).firstMatch(lower);
        if (splitCountMatch != null &&
            (lower.contains('per orang') || lower.contains('masing-masing'))) {
          final n = int.tryParse(splitCountMatch.group(1) ?? '0') ?? 0;
          if (n > 1) {
            return ParsedTransaction(
              amount: amount / n,
              currency: detectedCurrency,
              category: category,
              description: noteFrom(
                noteText,
                amount: noteAmount,
                accountName: accountName,
              ),
              isIncome: isIncome,
              type: finalType,
              scope: finalScope,
              date: parsedDate,
              accountId: accountId,
              accountName: accountName,
              goalId: goalId,
              goalName: goalName,
            );
          }
        }

        // "patungan 4 orang 200rb", "bagi tagihan 600rb berempat": the total of
        // a shared bill. The chat asks which part to record.
        int? sharedBy;
        if (!isIncome && finalType == 'expense') {
          final withNumber = RegExp(
            r'(?:patungan|urunan|iuran|split|bagi(?:\s+rata)?|dibagi)\D{0,25}?\b(\d{1,2})\s*(?:orang|org|pax|ppl|people|ways)\b',
          ).firstMatch(lower);
          final withWord = RegExp(
            r'\b(?:ber|dibagi\s+)?(bertiga|berempat|berlima|berenam|bertujuh|berdelapan)\b',
          ).firstMatch(lower);
          const byWord = {
            'bertiga': 3,
            'berempat': 4,
            'berlima': 5,
            'berenam': 6,
            'bertujuh': 7,
            'berdelapan': 8,
          };
          final n = withNumber != null
              ? int.tryParse(withNumber.group(1)!)
              : (withWord != null &&
                        RegExp(
                          r'\b(?:bagi|patungan|urunan|iuran|split|dibagi)\b',
                        ).hasMatch(lower)
                    ? byWord[withWord.group(1)!]
                    : null);
          if (n != null && n > 1) sharedBy = n;
        }

        // "dibayarin temen", "ditraktir andi", "paid for me": not the person's money.
        final paidByOther =
            !isIncome &&
            finalType == 'expense' &&
            RegExp(
              r'\b(?:dibayar(?:in|kan|i)|ditraktir|ditalangi|ditanggung|dibayarkan)\b|\b(?:paid\s+for\s+me|treated\s+me|bayarin\s+(?:aku|gue|gua|saya))\b',
            ).hasMatch(lower);

        return ParsedTransaction(
          amount: amount,
          currency: detectedCurrency,
          category: category,
          description: noteFrom(
            noteText,
            amount: noteAmount,
            accountName: accountName,
          ),
          isIncome: isIncome,
          type: finalType,
          scope: finalScope,
          date: parsedDate,
          accountId: accountId,
          accountName: accountName,
          goalId: goalId,
          goalName: goalName,
          splitCount: sharedBy,
          paidByOther: paidByOther,
        );
      }
    } catch (e) {
      // ignore parsing errors for scaffold
    }
    return null;
  }

  Future<Map<String, dynamic>?> parseDeleteIntent(String text) async {
    final lower = text.toLowerCase();
    // English: "delete last transaction", "remove last 2", "undo".
    final enLast = RegExp(
      r'^\s*(?:(?:delete|remove)\s+(?:the\s+)?last(?:\s+(\d+))?(?:\s+(?:transactions?|entries|entry|one|ones))?|undo(?:\s+(?:the\s+)?last(?:\s+(?:transaction|entry))?)?)\s*[.!]?\s*$',
    ).firstMatch(lower);
    if (enLast != null) {
      final n = int.tryParse(enLast.group(1) ?? '') ?? 1;
      if (n > 0) return {'mode': 'last', 'count': n};
    }

    if (!lower.contains('hapus') &&
        !lower.contains('delete') &&
        !lower.contains('hapuskan'))
      return null;

    // match "hapus 3 transaksi terakhir"
    final lastMatch = RegExp(
      r'hapus\s+(\d+)\s+transaksi\s+terakhir',
    ).firstMatch(lower);
    if (lastMatch != null) {
      final n = int.tryParse(lastMatch.group(1) ?? '0') ?? 0;
      if (n > 0) return {'mode': 'last', 'count': n};
    }

    // match "hapus transaksi terakhir" or "hapus terakhir" -> default to 1
    final lastImplicit = RegExp(
      r'hapus(?:\s+transaksi)?\s+(?:yang\s+)?terakhir',
    ).firstMatch(lower);
    if (lastImplicit != null) {
      return {'mode': 'last', 'count': 1};
    }

    // match "hapus transaksi 09/08(/2025)" or "hapus 09-08-2025"
    final numericDate = RegExp(
      r'hapus(?:\s+transaksi)?\s+(\d{1,2})[\/\-](\d{1,2})(?:[\/\-](\d{4}))?',
    );
    final mNum = numericDate.firstMatch(lower);
    if (mNum != null) {
      final d = int.tryParse(mNum.group(1) ?? '0') ?? 0;
      final m = int.tryParse(mNum.group(2) ?? '0') ?? 0;
      final y =
          int.tryParse(mNum.group(3) ?? '${DateTime.now().year}') ??
          DateTime.now().year;
      if (d > 0 && m > 0) {
        final start = DateTime(y, m, d);
        final end = start
            .add(const Duration(days: 1))
            .subtract(const Duration(milliseconds: 1));
        return {'mode': 'range', 'start': start, 'end': end};
      }
    }

    // match period keywords like "hari ini", "kemarin", "bulan lalu"
    final now = DateTime.now();
    if (lower.contains('hari ini') || lower.contains('today')) {
      final start = DateTime(now.year, now.month, now.day);
      final end = start
          .add(const Duration(days: 1))
          .subtract(const Duration(milliseconds: 1));
      return {'mode': 'range', 'start': start, 'end': end};
    }
    if (lower.contains('kemarin') || lower.contains('yesterday')) {
      final day = DateTime(
        now.year,
        now.month,
        now.day,
      ).subtract(const Duration(days: 1));
      final start = DateTime(day.year, day.month, day.day);
      final end = start
          .add(const Duration(days: 1))
          .subtract(const Duration(milliseconds: 1));
      return {'mode': 'range', 'start': start, 'end': end};
    }
    if (lower.contains('bulan ini') || lower.contains('this month')) {
      final start = DateTime(now.year, now.month, 1);
      final end = DateTime(
        now.year,
        now.month + 1,
        1,
      ).subtract(const Duration(milliseconds: 1));
      return {'mode': 'range', 'start': start, 'end': end};
    }

    // match "hapus seluruh transaksi" or "hapus semua transaksi" -> all transactions
    if (lower.contains('seluruh transaksi') ||
        lower.contains('semua transaksi') ||
        lower.contains('hapus semua')) {
      return {'mode': 'all'};
    }

    return null;
  }

  // --- New: Rule-based intent parser to return structured intents for the chat UI ---
  Future<Map<String, dynamic>> parseIntent(
    String text, {
    String? groupId,
  }) async {
    final lower = text.toLowerCase().trim();

    // "hapus semua transaksi" is a delete (asked to confirm in the chat), not a
    // reset: it would otherwise match the reset keyword "hapus semua" and the
    // chat, which has no reset flow, would ask for an amount.
    if (lower.contains('transaksi')) {
      final del = await parseDeleteIntent(text);
      if (del != null) {
        return {
          'intent': 'delete',
          'confidence': 0.95,
          'delete': del,
          'raw': text,
        };
      }
    }

    // Exchange rates come before the question detector: "berapa kurs usd?" is
    // a rate lookup, not a report question.
    final fxCmd = _parseFxRateCommand(text, lower);
    if (fxCmd != null) {
      return {
        ...fxCmd,
        'period': {'isPeriod': false},
        'raw': text,
      };
    }

    // 1) reset intent (per kantong/group)
    final resetKeywords = [
      'reset',
      'clear',
      'hapus semua',
      'kosongkan',
      'clear all',
      '0kan',
      'bersihkan',
      'reset semua',
    ];
    if (resetKeywords.any((k) => lower.contains(k))) {
      // Extract target: personal atau group name
      String? target;

      // Check if personal
      if (lower.contains('personal') || lower.contains('pribadi')) {
        target = 'personal';
      } else {
        // Try to extract group name after reset keyword
        // e.g., "reset family", "reset kantor", "clear keluarga"
        for (final keyword in resetKeywords) {
          final pattern = RegExp('$keyword\\s+(.+)', caseSensitive: false);
          final match = pattern.firstMatch(text);
          if (match != null) {
            target = match.group(1)?.trim();
            break;
          }
        }
      }

      return {
        'intent': 'reset',
        'confidence': 0.95,
        'target': target, // 'personal', group name, or null (ask user)
        'raw': text,
      };
    }

    // 2) delete intent (explicit)
    final deleteSpec = await parseDeleteIntent(text);
    if (deleteSpec != null) {
      return {
        'intent': 'delete',
        'confidence': 0.95,
        'delete': deleteSpec,
        'raw': text,
      };
    }

    // 3) check for summary/list intents
    final wantsSummary = [
      'ringkasan',
      'rekap',
      'summary',
      'recap',
      'overview',
      'total',
      'berapa',
      'pendapatan',
      'pengeluaran',
      'saldo',
      // English questions
      'how much',
      'balance',
      'what did i spend',
    ].any((k) => RegExp('\\b${RegExp.escape(k)}\\b').hasMatch(lower));
    // Whole words only: "list" must not fire inside "listrik" (electricity).
    final wantsList = [
      'daftar',
      'tampilkan',
      'catatan',
      'list',
      'show',
      'lihat',
    ].any((k) => RegExp('\\b${RegExp.escape(k)}\\b').hasMatch(lower));

    // "pendapatan freelance 2jt" or "beli catatan 20rb" carry an amount and no
    // question: they are entries, not requests for a summary or list.
    final asksSomething = RegExp(
      r'\?|\b(berapa|apa|how much|what|show|tampilkan|lihat|daftar|list|ringkasan|rekap|summary|recap|overview|total)\b',
    ).hasMatch(lower);
    final looksLikeEntry = _parseAmount(text) != null && !asksSomething;

    // 4) attempt to parse period from text (basic)
    Map<String, dynamic> parsePeriod(String input) {
      final now = DateTime.now();
      if (input.contains('hari ini') || input.contains('today')) {
        final start = DateTime(now.year, now.month, now.day);
        final end = start
            .add(const Duration(days: 1))
            .subtract(const Duration(milliseconds: 1));
        return {
          'isPeriod': true,
          'start': start,
          'end': end,
          'label': 'hari ini',
          'periodKey': 'day',
        };
      }
      if (input.contains('kemarin') || input.contains('yesterday')) {
        final d = DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(const Duration(days: 1));
        final start = DateTime(d.year, d.month, d.day);
        final end = start
            .add(const Duration(days: 1))
            .subtract(const Duration(milliseconds: 1));
        return {
          'isPeriod': true,
          'start': start,
          'end': end,
          'label': 'kemarin',
          'periodKey': 'day',
        };
      }
      if (input.contains('minggu ini') || input.contains('this week')) {
        final weekdayOffset = now.weekday - 1;
        final start = DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(Duration(days: weekdayOffset));
        final end = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
        return {
          'isPeriod': true,
          'start': start,
          'end': end,
          'label': 'minggu ini',
          'periodKey': 'week',
        };
      }
      if (input.contains('bulan lalu') || input.contains('last month')) {
        final prevMonth = DateTime(now.year, now.month - 1, 1);
        final start = DateTime(prevMonth.year, prevMonth.month, 1);
        final end = DateTime(
          prevMonth.year,
          prevMonth.month + 1,
          1,
        ).subtract(const Duration(milliseconds: 1));
        return {
          'isPeriod': true,
          'start': start,
          'end': end,
          'label': 'bulan lalu',
          'periodKey': 'month',
        };
      }
      if (input.contains('siklus gaji') ||
          input.contains('payday cycle') ||
          input.contains('periode gajian')) {
        final w = CashflowService.windowForDay(
          CashflowService.instance.paydayDay.value,
          now: now,
        );
        return {
          'isPeriod': true,
          'start': w.start,
          'end': w.end,
          'label': tr('siklus gaji', 'payday cycle'),
          'periodKey': 'month',
        };
      }
      if (input.contains('bulan ini') || input.contains('this month')) {
        final start = DateTime(now.year, now.month, 1);
        final end = DateTime(
          now.year,
          now.month + 1,
          1,
        ).subtract(const Duration(milliseconds: 1));
        return {
          'isPeriod': true,
          'start': start,
          'end': end,
          'label': 'bulan ini',
          'periodKey': 'month',
        };
      }
      if (input.contains('tahun ini') || input.contains('this year')) {
        final start = DateTime(now.year, 1, 1);
        final end = DateTime(
          now.year + 1,
          1,
          1,
        ).subtract(const Duration(milliseconds: 1));
        return {
          'isPeriod': true,
          'start': start,
          'end': end,
          'label': '${now.year}',
          'periodKey': 'year',
        };
      }
      if (RegExp(
        r'\b(7\s*hari\s*terakhir|last\s*7\s*days)\b',
      ).hasMatch(input)) {
        final end = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
        final start = DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(const Duration(days: 6));
        return {
          'isPeriod': true,
          'start': start,
          'end': end,
          'label': '7 hari terakhir',
          'periodKey': 'week',
        };
      }
      if (RegExp(
        r'\b(30\s*hari\s*terakhir|last\s*30\s*days|sebulan\s*terakhir)\b',
      ).hasMatch(input)) {
        final end = DateTime(now.year, now.month, now.day, 23, 59, 59, 999);
        final start = DateTime(
          now.year,
          now.month,
          now.day,
        ).subtract(const Duration(days: 29));
        return {
          'isPeriod': true,
          'start': start,
          'end': end,
          'label': '30 hari terakhir',
          'periodKey': 'month',
        };
      }

      // Named month e.g. "oktober", "october 2026", "jan 2025"
      const monthMap = <String, int>{
        'januari': 1,
        'january': 1,
        'jan': 1,
        'februari': 2,
        'february': 2,
        'feb': 2,
        'maret': 3,
        'march': 3,
        'mar': 3,
        'april': 4,
        'apr': 4,
        'mei': 5,
        'may': 5,
        'juni': 6,
        'june': 6,
        'jun': 6,
        'juli': 7,
        'july': 7,
        'jul': 7,
        'agustus': 8,
        'august': 8,
        'agu': 8,
        'ags': 8,
        'aug': 8,
        'september': 9,
        'sept': 9,
        'sep': 9,
        'oktober': 10,
        'october': 10,
        'okt': 10,
        'oct': 10,
        'november': 11,
        'nov': 11,
        'desember': 12,
        'december': 12,
        'des': 12,
        'dec': 12,
      };
      final monthRegex = RegExp(
        r'\b(januari|january|jan|februari|february|feb|maret|march|mar|april|apr|mei|may|juni|june|jun|juli|july|jul|agustus|august|agu|ags|aug|september|sept|sep|oktober|october|okt|oct|november|nov|desember|december|des|dec)(?:\s+(\d{4}))?\b',
      );
      final namedMonthMatch = monthRegex.firstMatch(input);
      if (namedMonthMatch != null) {
        final token = namedMonthMatch.group(1) ?? '';
        final mNum = monthMap[token];
        if (mNum != null) {
          final explicitYear = int.tryParse(namedMonthMatch.group(2) ?? '');
          final year =
              explicitYear ?? (mNum > now.month ? now.year - 1 : now.year);
          final start = DateTime(year, mNum, 1);
          final end = DateTime(
            year,
            mNum + 1,
            1,
          ).subtract(const Duration(milliseconds: 1));
          const displayNames = [
            'Januari',
            'Februari',
            'Maret',
            'April',
            'Mei',
            'Juni',
            'Juli',
            'Agustus',
            'September',
            'Oktober',
            'November',
            'Desember',
          ];
          return {
            'isPeriod': true,
            'start': start,
            'end': end,
            'label': '${displayNames[mNum - 1]} $year',
            'periodKey': 'month',
          };
        }
      }

      // numeric date dd/mm[/yyyy]
      final numericDate = RegExp(
        r'(?:pada\s*)?(\d{1,2})[\/\-](\d{1,2})(?:[\/\-](\d{4}))?',
      );
      final m = numericDate.firstMatch(input);
      if (m != null) {
        final d = int.tryParse(m.group(1) ?? '0') ?? 0;
        final mm = int.tryParse(m.group(2) ?? '0') ?? 0;
        final yy = int.tryParse(m.group(3) ?? '${now.year}') ?? now.year;
        if (d > 0 && mm > 0) {
          final start = DateTime(yy, mm, d);
          final end = start
              .add(const Duration(days: 1))
              .subtract(const Duration(milliseconds: 1));
          return {
            'isPeriod': true,
            'start': start,
            'end': end,
            'label':
                '${d.toString().padLeft(2, '0')}/${mm.toString().padLeft(2, '0')}/$yy',
            'periodKey': 'day',
          };
        }
      }

      return {'isPeriod': false};
    }

    final period = parsePeriod(lower);

    final hasCurrencyAmount = RegExp(
      r'(?:\brp\.?\s*\d|\d[\d.,]*\s*(?:rb|ribu|k|jt|juta|m|usd|sgd|eur)\b)',
    ).hasMatch(lower);

    // 3b) PDF/CSV report export commands ("buat laporan pdf oktober 2026",
    // "export pdf makanan bulan ini") — allowed even when a year/day number appears.
    if (!hasCurrencyAmount) {
      final reportCmd = _parseReportCommand(lower);
      if (reportCmd != null) {
        return {...reportCmd, 'period': period, 'raw': text};
      }
    }

    // Conversational Q&A queries (budget, account balance, goal progress,
    // month comparison, category/item spend, safe-to-spend, cashflow forecast)
    // — only when not recording an amount.
    if (parseAmount(text) == null) {
      final query = _parseChatQuery(lower);
      if (query != null) {
        return {
          'intent': 'query',
          'confidence': 0.92,
          'queryType': query['queryType'],
          'target': query['target'],
          'period': period,
          'raw': text,
        };
      }
    }

    // If the user explicitly asked for a list or summary, prioritize that intent
    if ((wantsList || wantsSummary) && !looksLikeEntry) {
      // extract optional count for list requests, e.g. 'daftar 10 transaksi terakhir'
      int? extractCount(String s) {
        final m = RegExp(r'(?:daftar|tampilkan)\s+(\d{1,3})').firstMatch(s);
        if (m != null) return int.tryParse(m.group(1) ?? '0');
        // also support word numbers like 'daftar sepuluh' (basic)
        final wordMatch = RegExp(
          r'(?:daftar|tampilkan)\s+([a-z\-\s]+)\s+transaksi',
        ).firstMatch(s);
        if (wordMatch != null) {
          final w = (wordMatch.group(1) ?? '').trim();
          // simple mapping for common words
          final map = {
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
          if (map.containsKey(w)) return map[w];
        }
        return null;
      }

      if (wantsList) {
        final count = extractCount(lower) ?? 10; // default 10
        return {
          'intent': 'list',
          'confidence': 0.9,
          'period': period,
          'count': count,
          'raw': text,
        };
      }

      if (wantsSummary) {
        return {
          'intent': 'summary',
          'confidence': 0.9,
          'period': period,
          'raw': text,
        };
      }
    }

    // 3c) Phase 2 command intents (transfers, balance sync, installments, IOUs,
    // gold gram logs, recurring bills, goal deposits, group split-bill) — checked before generic create.
    final balanceSyncCmd = _parseBalanceSyncCommand(text, lower);
    if (balanceSyncCmd != null) {
      return {...balanceSyncCmd, 'period': period, 'raw': text};
    }

    final installmentCmd = _parseInstallmentCreateCommand(text, lower);
    if (installmentCmd != null) {
      return {...installmentCmd, 'period': period, 'raw': text};
    }

    final installmentPayCmd = _parseInstallmentPayCommand(text, lower);
    if (installmentPayCmd != null) {
      return {...installmentPayCmd, 'period': period, 'raw': text};
    }

    final iouSettleCmd = _parseIouSettleCommand(text, lower);
    if (iouSettleCmd != null) {
      return {...iouSettleCmd, 'period': period, 'raw': text};
    }

    final compoundIouCmd = _parseCompoundExpenseIouCommand(text, lower);
    if (compoundIouCmd != null) {
      return {...compoundIouCmd, 'period': period, 'raw': text};
    }

    final iouCmd = _parseIouCreateCommand(text, lower);
    if (iouCmd != null) {
      return {...iouCmd, 'period': period, 'raw': text};
    }

    final budgetCmd = await _parseBudgetSetCommand(text, lower, groupId);
    if (budgetCmd != null) {
      return {...budgetCmd, 'period': period, 'raw': text};
    }

    final transferCmd =
        _parseTransferCommand(text, lower) ??
        await _parseTransferToFrom(text, lower, groupId);
    if (transferCmd != null) {
      return {...transferCmd, 'period': period, 'raw': text};
    }

    final goldCmd = _parseGoldCommand(text, lower);
    if (goldCmd != null) {
      return {...goldCmd, 'period': period, 'raw': text};
    }

    final recurringCmd = _parseRecurringCommand(text, lower);
    if (recurringCmd != null) {
      return {...recurringCmd, 'period': period, 'raw': text};
    }

    final goalCmd = _parseGoalDepositCommand(text, lower);
    if (goalCmd != null) {
      return {...goalCmd, 'period': period, 'raw': text};
    }

    final splitCmd = _parseSplitBillCommand(text, lower);
    if (splitCmd != null) {
      return {...splitCmd, 'period': period, 'raw': text};
    }

    // 4) parse transactions (single or batch) -- only if not explicitly asking for list/summary
    // "Pendapatan ke BRI: gaji 10jt, bonus 5jt" or "gaji 10jt, bonus 5jt.
    // Semua masuk BRI": one account / direction shared by every item.
    final originalText = text;
    var parsedList = <ParsedTransaction>[];
    // A long message can hold several dated lists, each with its own account:
    // "Tanggal 11 Desember jajan 10rb, baju 150rb. Semua dari BRI. Tanggal 12
    // Desember sepatu 150rb. Semua dari Jago". Every block is read on its own,
    // and the date at its head goes to each entry that names no date.
    final blocks =
        splitBulkBlocks(text) ??
        (RegExp(r'\bsemua', caseSensitive: false).hasMatch(text)
            ? [BulkBlock(text, null)]
            : null);
    if (blocks != null) {
      for (final block in blocks) {
        var blockText = block.text;
        var blockDate = block.date;
        // "Semua dari BRI tanggal 11 desember": the date can sit in the
        // closing clause instead of at the head.
        if (blockDate == null) {
          final lines = blockText.split('\n');
          final all = RegExp(
            r'\bsemua(?:nya)?\b',
            caseSensitive: false,
          ).firstMatch(lines.last);
          if (all != null) {
            final tail = splitTrailingDate(lines.last.substring(all.start));
            if (tail != null) {
              blockDate = tail.date;
              lines[lines.length - 1] =
                  lines.last.substring(0, all.start) + tail.rest;
              blockText = lines.join('\n');
            }
          }
        }
        var list = await _parseItemList(blockText, groupId: groupId);
        if (blockDate != null) {
          final now = DateTime.now();
          final stamp = DateTime(
            blockDate.year,
            blockDate.month,
            blockDate.day,
            now.hour,
            now.minute,
          );
          list = [
            for (final t in list) t.date == null ? t.copyWith(date: stamp) : t,
          ];
        }
        parsedList.addAll(list);
      }
    } else {
      parsedList = await _parseItemList(text, groupId: groupId);
    }

    if (parsedList.isNotEmpty) {
      // if any parsed transaction is shared, attempt to ensure a group exists and include groupId
      String? resolvedGroupId = groupId;
      try {
        final anyShared = parsedList.any((p) => p.scope == 'shared');
        if (anyShared && resolvedGroupId == null) {
          resolvedGroupId = await _getOrCreateGroupForText(text);
        }
      } catch (_) {}

      return {
        'intent': 'create',
        'confidence': 0.9,
        'transactions': parsedList,
        'period': period,
        'groupId': resolvedGroupId,
        'raw': originalText,
      };
    }

    // Level 2 semantic intent recognition for natural phrasing without amounts
    if (_parseAmount(text) == null) {
      final semanticIntent = SemanticTextEngine.instance.classifyIntent(text);
      if (semanticIntent != null && semanticIntent.intent == 'query') {
        return {
          'intent': 'query',
          'confidence': semanticIntent.confidence,
          'queryType': semanticIntent.queryType,
          'target': null,
          'period': period,
          'raw': originalText,
        };
      }
    }

    // 6) fallback: return unknown with low confidence
    return {'intent': 'unknown', 'confidence': 0.3, 'raw': originalText};
  }

  /// The entries in one list of items: a whole message, or one block of a long
  /// one. Reads a shared account / direction ("... Semua dari BRI") and gives
  /// it to every entry that names none.
  Future<List<ParsedTransaction>> _parseItemList(
    String text, {
    String? groupId,
  }) async {
    final shared = _extractSharedBatchContext(text);
    final body = shared != null ? shared.items : text;
    final parts = _splitImplicitItems(body)
        .expand(
          (chunk) => chunk.split(
            RegExp(
              // A comma inside a number ("1,5jt") is not a separator, and "lalu"
              // after a time word ("2 hari lalu", "senin lalu") means "ago",
              // not "then".
              r'(?<!\d),|,(?!\d)|[;\n\\/\|]|\bdan\b|\band\b|\bkemudian\b|(?<!\b(?:hari|minggu|bulan|tahun|jam|menit|senin|selasa|rabu|kamis|jumat|sabtu|ahad)\s)\blalu\b|\bterus\b|\bserta\b',
              caseSensitive: false,
            ),
          ),
        )
        // List bullets ("- jajan 10rb") are not part of the note.
        .map((s) => s.replaceFirst(RegExp(r'^[\s\-–•*·]+'), '').trim())
        // "nasi goreng 20rb sama es teh 5rb": "sama" joins, it is not the item.
        .map(
          (s) => s
              .replaceFirst(
                RegExp(
                  r'^(?:sama|dengan|plus|serta|with|plus)\s+',
                  caseSensitive: false,
                ),
                '',
              )
              .trim(),
        )
        .where((s) => s.isNotEmpty)
        .toList();
    var parsedList = <ParsedTransaction>[];
    for (final p in parts) {
      final pParsed = await parseText(
        p,
        groupId: groupId,
        // One account for the whole list wins over the single-account default.
        useDefaultAccount: shared?.account == null,
      );
      if (pParsed != null) parsedList.add(pParsed);
    }
    if (shared != null && parsedList.isNotEmpty) {
      parsedList = await _applySharedBatchContext(
        shared,
        parts,
        parsedList,
        groupId,
      );
    }
    return parsedList;
  }

  /// Finds an account and/or direction that applies to every item of a list:
  /// a header ("Pendapatan ke BRI:", "Pengeluaran pakai BCA:", "Pemasukan:")
  /// or a closing clause ("... Semua masuk dalam BRI"). Returns null for
  /// ordinary sentences, and when no amount is left in the item text.
  _SharedBatchContext? _extractSharedBatchContext(String text) {
    String? kind;
    String? account;
    var items = text.trim();

    bool? incomeOf(String? word) {
      if (word == null) return null;
      final w = word.toLowerCase();
      if (RegExp(
        r'^(pendapatan|pemasukan|penghasilan|income|masuk)$',
      ).hasMatch(w)) {
        return true;
      }
      if (RegExp(r'^(pengeluaran|expenses?|belanja|spending)$').hasMatch(w)) {
        return false;
      }
      return null;
    }

    final header = RegExp(
      r'^\s*(pendapatan|pemasukan|penghasilan|income|pengeluaran|expenses?|belanja|spending)?\s*'
      r'(?:(?:ke|di|dari|pakai|pake|via|lewat|into|to|from|using|in)\s+(?:rekening\s+|akun\s+|account\s+|bank\s+)?([^:\n,;]{2,30}?))?\s*:\s*(.+)$',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(items);
    bool? income;
    if (header != null &&
        (header.group(1) != null || header.group(2) != null)) {
      kind = header.group(1);
      account = header.group(2)?.trim();
      income = incomeOf(kind);
      items = header.group(3)!.trim();
    }

    final tail = RegExp(
      r'[\s.,;]*\b(?:semua(?:nya)?|seluruhnya|all(?:\s+of\s+it)?)\s+'
      r'(?:masuk|ke|pakai|pake|via|dari|lewat|in|into|to|from|using|dalam|di)'
      r'(?:\s+(?:ke|dalam|di|to|into|in))?\s+'
      r'(?:rekening\s+|akun\s+|account\s+|bank\s+)?([A-Za-z0-9][A-Za-z0-9 ]{1,28}?)[\s.!]*$',
      caseSensitive: false,
    ).firstMatch(items);
    if (tail != null && account == null) {
      account = tail.group(1)?.trim();
      items = items.substring(0, tail.start).trim();
    } else if (tail != null) {
      items = items.substring(0, tail.start).trim();
    }

    if (account == null && income == null) return null;
    if (items == text.trim()) return null;
    if (!RegExp(r'\d').hasMatch(items)) return null;
    return _SharedBatchContext(items: items, account: account, income: income);
  }

  Future<List<ParsedTransaction>> _applySharedBatchContext(
    _SharedBatchContext ctx,
    List<String> parts,
    List<ParsedTransaction> parsed,
    String? groupId,
  ) async {
    var out = parsed;
    final account = ctx.account;
    if (account != null && account.isNotEmpty) {
      // Resolve the account once, through the same lookup (and auto-create)
      // a single "... ke BRI" sentence uses, so the whole list lands in one
      // account and nothing is created twice.
      String? id;
      String? name;
      for (final t in out) {
        if (t.accountId != null || t.accountName != null) continue;
        final anchor = parts.isNotEmpty ? parts.first : '';
        final linked = await parseText(
          '$anchor ${(ctx.income ?? t.isIncome) ? 'ke' : 'pakai'} $account',
          groupId: groupId,
        );
        id = linked?.accountId;
        name = linked?.accountName;
        break;
      }
      if (id != null || name != null) {
        out = [
          for (final t in out)
            (t.accountId == null && t.accountName == null)
                ? t.copyWith(accountId: id, accountName: name)
                : t,
        ];
      }
    }
    final income = ctx.income;
    if (income != null) {
      out = [
        for (final t in out)
          t.isIncome == income || t.type == 'saving'
              ? t
              : t.copyWith(
                  isIncome: income,
                  type: income ? 'income' : 'expense',
                  category: income ? 'Other Income' : t.category,
                ),
      ];
    }
    return out;
  }

  /// "parkir 5rb tol 20rb" is two entries even without "dan" or a comma.
  /// Only splits at amounts that carry a clear money marker (5rb, 1,5jt, 25k,
  /// Rp 20.000), when each part starts with a word, so "beli 2 roti 15000"
  /// and "sepatu 500rb diskon 50rb" stay as one.
  List<String> _splitImplicitItems(String text) {
    final amt = RegExp(
      r'(?:rp\.?\s*)?\d+(?:[.,]\d+)*\s*(?:rb|ribu|thousand|jt|juta|million|k)\b|\brp\.?\s*\d+(?:[.,]\d+)*',
      caseSensitive: false,
    );
    final hits = amt.allMatches(text).toList();
    if (hits.length < 2) return [text];
    // Not for multipliers ("2x 15rb") or quantity phrases.
    if (RegExp(r'\d\s*[x×]\s*\d', caseSensitive: false).hasMatch(text)) {
      return [text];
    }
    final blocked = RegExp(
      r'^(?:diskon|discount|potongan|promo|cashback|kembalian|change|ongkir|tip|pajak|tax|admin|dari|ke|pakai|pake|via|lewat|with|from|using|at|di|untuk|for|kemarin|tadi|yesterday|today|hari|minggu|bulan|tahun|lalu|ago)\b',
      caseSensitive: false,
    );
    final letters = RegExp(r'[a-zA-Z]');
    if (!letters.hasMatch(text.substring(0, hits.first.start))) return [text];

    final out = <String>[];
    var from = 0;
    for (var i = 0; i < hits.length - 1; i++) {
      final middle = text.substring(hits[i].end, hits[i + 1].start).trim();
      if (!letters.hasMatch(middle) || blocked.hasMatch(middle)) continue;
      out.add(text.substring(from, hits[i].end));
      from = hits[i].end;
    }
    out.add(text.substring(from));
    return out.length > 1 ? out : [text];
  }

  /// "anggaran makan 1jt per bulan", "set budget transport 500rb", "batasi
  /// pengeluaran belanja 2jt": setting a monthly limit, not spending money.
  /// Questions about a budget ("sisa budget makan") carry no amount and are
  /// answered elsewhere.
  static const _fxNames = {
    'usd': 'USD',
    'dollar': 'USD',
    'dolar': 'USD',
    'us\$': 'USD',
    '\$': 'USD',
    'eur': 'EUR',
    'euro': 'EUR',
    'gbp': 'GBP',
    'pound': 'GBP',
    'poundsterling': 'GBP',
    'sgd': 'SGD',
    'myr': 'MYR',
    'ringgit': 'MYR',
    'aud': 'AUD',
    'jpy': 'JPY',
    'yen': 'JPY',
  };

  /// Exchange-rate commands: "kurs usd 16500" (set), "kurs usd" (look up),
  /// "1 usd = 16.500" (set), "perbarui kurs" (fetch today's rates).
  Map<String, dynamic>? _parseFxRateCommand(String text, String lower) {
    final t = lower.trim();
    if (RegExp(
      r'^(?:tolong\s+)?(?:perbarui|update|refresh|segarkan|ambil|muat\s+ulang)\s+(?:kurs|rates?|exchange\s+rates?)(?:\s+(?:terbaru|sekarang|now|today|hari\s+ini))?[.!]?$',
    ).hasMatch(t)) {
      return {'intent': 'fx_refresh', 'confidence': 0.95};
    }
    final names = _fxNames.keys.map(RegExp.escape).join('|');
    final main = CurrencyService.instance.spec.value;

    double? valueOf(String rest) {
      var r = rest.trim().replaceAll(RegExp(r'^(?:rp\.?\s*|idr\s*)'), '');
      r = r.replaceAll(RegExp(r'[.!]+$'), '').trim();
      if (r.isEmpty) return null;
      if (main.decimalDigits == 0) return _parseAmount(r);
      final m = RegExp(r'^(\d+(?:[.,]\d+)?)\s*[a-z]{0,3}$').firstMatch(r);
      return m == null
          ? null
          : double.tryParse(m.group(1)!.replaceAll(',', '.'));
    }

    // "kurs usd 16500", "set rate usd to 16500", "atur kurs 1 usd = rp 16.500"
    final set = RegExp(
      '^(?:(?:set|atur|ubah|ganti|update|tetapkan)\\s+)?(?:kurs|rate|exchange\\s+rate)\\s+(?:1\\s*)?($names)\\s*(?:=|:|jadi|menjadi|is|to|at|ke)?\\s*(.+)\$',
    ).firstMatch(t);
    final eq = RegExp('^1\\s*($names)\\s*=\\s*(.+)\$').firstMatch(t);
    final m = set ?? eq;
    if (m != null) {
      final code = _fxNames[m.group(1)!]!;
      final v = valueOf(m.group(2)!);
      if (v != null && v > 0 && code != main.code) {
        return {
          'intent': 'fx_rate',
          'confidence': 0.93,
          'code': code,
          'perUnit': v,
        };
      }
      return null;
    }
    // "kurs usd", "kurs dolar hari ini", "berapa kurs usd?", "usd rate"
    final ask = RegExp(
      '^(?:berapa\\s+|cek\\s+|lihat\\s+|check\\s+|what(?:\'s|\\s+is)\\s+(?:the\\s+)?)?(?:kurs|rate|exchange\\s+rate)\\s+(?:1\\s*)?($names)(?:\\s+(?:hari\\s+ini|sekarang|today|now|saat\\s+ini))?\\s*\\??\$',
    ).firstMatch(t);
    if (ask != null) {
      final code = _fxNames[ask.group(1)!]!;
      if (code == main.code) return null;
      return {'intent': 'fx_rate', 'confidence': 0.9, 'code': code};
    }
    return null;
  }

  Future<Map<String, dynamic>?> _parseBudgetSetCommand(
    String text,
    String lower,
    String? groupId,
  ) async {
    final m = RegExp(
      r'^\s*(?:tolong\s+|please\s+)?'
      r'(?:(?:set|atur|buat|bikin|pasang|tetapkan|tentukan|ubah|ganti|update|create|make)\s+)?'
      r'(?:(?:budget|anggaran)(?:\s+(?:for|untuk|buat))?|batasi\s+(?:pengeluaran\s+)?|limit(?:asi)?\s+(?:pengeluaran\s+)?|max(?:imal|imum)?\s+(?:pengeluaran\s+|spending\s+)?|cap\s+)'
      r'\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(text.trim());
    if (m == null) return null;
    // Questions and lookups are not settings.
    if (RegExp(
      r'\b(?:sisa|tersisa|berapa|cek|lihat|status|check|remaining|left|how\s+much|apa)\b|\?',
      caseSensitive: false,
    ).hasMatch(lower)) {
      return null;
    }
    // "limit"/"max" alone are common words: they need the verb or the amount.
    final rest = m.group(1)!.trim();
    final limit = parseAmount(rest);
    if (limit == null || limit <= 0) return null;
    // What is left after the amount and the period words is the category.
    var words = noteFrom(rest, amount: limit)
        .replaceAll(
          RegExp(
            r'\b(?:per|tiap|setiap|sebulan|bulanan|bulan|monthly|month|every|a|jadi|ke|to|sebesar|untuk|buat|of|for|menjadi|=|:)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    String? category;
    if (words.isNotEmpty) {
      try {
        // Read the words as if someone had spent on them: "makan" is Food.
        category = (await parseText(
          '$words 10000',
          groupId: groupId,
        ))?.category;
      } catch (_) {}
      category ??= _matchCategoryByName(words);
    }
    return {
      'intent': 'budget_set',
      'confidence': 0.92,
      'category': category,
      'categoryText': words,
      'limit': limit,
    };
  }

  Map<String, dynamic>? _parseReportCommand(String lower) {
    final normalized = lower.replaceAll(RegExp(r'[?!.]'), ' ').trim();
    if (normalized.isEmpty) return null;

    final hasExplicitFormat = RegExp(r'\b(pdf|csv)\b').hasMatch(normalized);
    final hasReportVerb = RegExp(
      r'\b(export|ekspor|cetak|print|generate|buat(?:kan)?|bikin(?:kan)?|create|make|unduh|download|kirim)\b',
    ).hasMatch(normalized);
    final hasReportNoun = RegExp(
      r'\b(laporan|report|statement|rekap)\b',
    ).hasMatch(normalized);

    if (!hasExplicitFormat && !(hasReportVerb && hasReportNoun)) {
      return null;
    }
    if (!hasExplicitFormat &&
        !RegExp(
          r'\b(export|ekspor|cetak|print|statement|pdf|csv)\b',
        ).hasMatch(normalized)) {
      return null;
    }

    final format = RegExp(r'\bcsv\b').hasMatch(normalized) ? 'csv' : 'pdf';

    // Strip command & period boilerplate to see if the user filtered by a category
    // or note keyword (e.g. "buat laporan pdf makan bulan ini").
    var leftover = normalized
        .replaceAll(
          RegExp(
            r'\b(buat(?:kan)?|bikin(?:kan)?|cetak|print|export|ekspor|generate|create|make|unduh|download|kirim|tolong|please|dong|ya|file|dokumen|laporan|keuangan|transaksi|statement|report|rekap|pdf|csv|untuk|buat|of|for|from|dari|di|pada|bulan ini|bulan lalu|this month|last month|hari ini|today|kemarin|yesterday|minggu ini|this week|tahun ini|this year|7 hari terakhir|last 7 days|30 hari terakhir|last 30 days|sebulan terakhir)\b',
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'\b(januari|january|jan|februari|february|feb|maret|march|mar|april|apr|mei|may|juni|june|jun|juli|july|jul|agustus|august|agu|ags|aug|september|sept|sep|oktober|october|okt|oct|november|nov|desember|december|des|dec)(?:\s+\d{4})?\b',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return {
      'intent': 'report',
      'confidence': 0.94,
      'format': format,
      'category': leftover.isEmpty ? null : leftover,
    };
  }

  Map<String, String?>? _parseChatQuery(String lower) {
    final normalized = lower.replaceAll(RegExp(r'[?!.]'), '').trim();
    if (normalized.isEmpty) return null;

    // Safe-to-spend daily allowance query: "aman jajan berapa hari ini", "safe to spend today"
    if (RegExp(
      r'\b(aman\s+jajan|aman\s+belanja|jatah\s+harian|budget\s+harian|safe\s*to\s*spend|daily\s+allowance|spend\s+today|boleh\s+jajan)\b',
    ).hasMatch(normalized)) {
      return const {'queryType': 'safe_spend', 'target': null};
    }

    // Proactive cashflow forecast / bill crunch query: "proyeksi cashflow", "cashflow aman", "tagihan minggu depan"
    if (RegExp(
      r'\b(cashflow|arus\s+kas|proyeksi|forecast|tagihan\s+(?:mendatang|minggu\s+depan|bulan\s+ini)|upcoming\s+bills|running\s+hot)\b',
    ).hasMatch(normalized)) {
      return const {'queryType': 'cashflow', 'target': null};
    }

    // Diagnostic "why" spending query: "kenapa bulan ini boros?", "kok duit cepat habis?", "why did I spend so much?"
    if (RegExp(
      r'\b(?:kenapa|mengapa|knp|kok|why)\b.*\b(?:boros|boncos|cepat\s+habis|cepet\s+habis|habis|naik|bengkak|membengkak|melonjak|spend\s+so\s+much|spending\s+spike|running\s+out)\b',
    ).hasMatch(normalized)) {
      return const {'queryType': 'why_spend', 'target': null};
    }

    // Biggest spending: "pengeluaran terbesar", "biggest expense this month",
    // "top spending", "paling boros", "kategori terbesar"
    if (RegExp(
      r'\b(?:(?:pengeluaran|pengeluarannya|belanja|expense|expenses|spending)\s+(?:terbesar|tertinggi|paling\s+besar)|(?:terbesar|tertinggi)\s+(?:pengeluaran|belanja)|(?:biggest|largest|highest|top)\s+(?:expense|expenses|spending|spend|category|categories)|paling\s+boros|kategori\s+(?:terbesar|terboros)|boros\s+di\s+mana|where\s+(?:did|does)\s+my\s+money\s+go)\b',
    ).hasMatch(normalized)) {
      return const {'queryType': 'top_expense', 'target': null};
    }

    // Month-over-month comparison
    if (RegExp(
      r'\b(banding\w*|dibanding\w*|vs\s+bulan\s+lalu|compare|last\s+month\s+vs)\b',
    ).hasMatch(normalized)) {
      return const {'queryType': 'compare', 'target': null};
    }

    // PayLater / Cicilan status query: "cek cicilan", "total hutang paylater", "sisa cicilan"
    if (RegExp(
          r'\b(cicilan|paylater|spaylater|kredivo|gopaylater|installments?)\b',
        ).hasMatch(normalized) &&
        RegExp(
          r'\b(cek|daftar|list|total|sisa|berapa|ada|status|check|show|remaining)\b',
        ).hasMatch(normalized)) {
      return const {'queryType': 'installment', 'target': null};
    }

    // Open IOU / Talangan / Reimburse query: "cek piutang", "siapa masih hutang", "reimburse belum cair"
    if (RegExp(
          r'\b(piutang|talangan|kasbon|hutang\w*|utang\w*|reimburse?\w*|who\s+owes|check\s+ious?)\b',
        ).hasMatch(normalized) &&
        RegExp(
          r'\b(cek|daftar|list|siapa|belum|status|ada|berapa|who|check|show|open)\b',
        ).hasMatch(normalized)) {
      return const {'queryType': 'iou', 'target': null};
    }

    // Remaining budget query: "sisa budget makan", "budget transportasi berapa", "remaining budget food"
    final budgetMatch = RegExp(
      r'(?:sisa\s+(?:budget|anggaran)|remaining\s+budget|budget\s+left|cek\s+(?:budget|anggaran)|(?:budget|anggaran))\s*(.*?)\s*(?:berapa|tinggal\s+berapa|bulan\s+ini|left)?$',
    ).firstMatch(normalized);
    if (budgetMatch != null &&
        (normalized.contains('budget') || normalized.contains('anggaran'))) {
      final rawTarget = (budgetMatch.group(1) ?? '')
          .replaceAll(
            RegExp(
              r'\b(berapa|sisa|tinggal|left|this month|bulan ini|untuk|buat)\b',
            ),
            '',
          )
          .trim();
      return {
        'queryType': 'budget',
        'target': rawTarget.isEmpty ? null : rawTarget,
      };
    }

    // Goal progress query: "target rumah kurang berapa", "progress target umroh", "goal emergency fund"
    if (RegExp(r'\b(target|goal)\b').hasMatch(normalized) &&
        RegExp(
          r'\b(berapa|kurang|progress|progres|sisa|left|how much|status|cek)\b',
        ).hasMatch(normalized)) {
      final cleaned = normalized
          .replaceAll(
            RegExp(
              r'\b(berapa|kurang|tinggal|lagi|progress|progres|sisa|left|how much|status|cek|tabungan|target|goal)\b',
            ),
            '',
          )
          .trim();
      return {'queryType': 'goal', 'target': cleaned.isEmpty ? null : cleaned};
    }

    // Specific account balance query: "saldo bca berapa", "cek saldo gopay", "balance of cash"
    final accountMatch = RegExp(
      r'^(?:cek\s+|berapa\s+)?(?:saldo|balance)\s+(?:di\s+|akun\s+|rekening\s+|of\s+|in\s+)?(.+?)(?:\s+(?:berapa|sekarang|now))?$',
    ).firstMatch(normalized);
    if (accountMatch != null) {
      final candidate = (accountMatch.group(1) ?? '').trim();
      const periodWords = {
        'bulan ini',
        'bulan lalu',
        'hari ini',
        'kemarin',
        'minggu ini',
        'this month',
        'last month',
        'today',
        'yesterday',
        'bersih',
        'net',
        'berapa',
      };
      if (candidate.isNotEmpty && !periodWords.contains(candidate)) {
        return {'queryType': 'account', 'target': candidate};
      }
    }

    // Category / topic spend query: "habis berapa buat kopi", "pengeluaran makan bulan ini", "spent on lunch"
    final catMatch = RegExp(
      r'(?:habis\s+berapa|keluar\s+berapa|berapa(?:\s+pengeluaran)?|pengeluaran|total|spent|spending)\s+(?:untuk|buat|on|for|di)?\s*([a-z0-9\s&\-]+?)(?:\s+(?:hari ini|kemarin|minggu ini|bulan ini|bulan lalu|today|yesterday|this week|this month|last month|berapa))*$',
    ).firstMatch(normalized);
    if (catMatch != null &&
        RegExp(
          r'\b(berapa|habis|spent|spending|total)\b',
        ).hasMatch(normalized)) {
      final rawTopic = (catMatch.group(1) ?? '').trim();
      const genericTopics = {
        '',
        'pengeluaran',
        'pemasukan',
        'pendapatan',
        'semua',
        'total',
        'uang',
        'duid',
        'duit',
        'expenses',
        'expense',
        'income',
        'all',
        'bulan ini',
        'bulan lalu',
        'hari ini',
        'kemarin',
        'minggu ini',
        'this month',
        'last month',
        'today',
        'yesterday',
        'this week',
      };
      if (!genericTopics.contains(rawTopic)) {
        return {'queryType': 'category', 'target': rawTopic};
      }
    }

    return null;
  }

  Map<String, dynamic>? _parseTransferCommand(String text, String lower) {
    // Wallet top-up from another account: "isi gopay 100rb dari bca",
    // "top up ovo from bri 50k". Only for known wallets as the destination.
    final topUp = RegExp(
      r'\b(?:isi(?:\s+saldo)?|top\s*-?\s*up|topup)\s+(gopay|ovo|dana(?!\s+(?:darurat|pendidikan|cadangan|pensiun|haji|umroh|kuliah|sekolah|rumah|liburan))|shopeepay|shopee\s*pay|linkaja|link\s*aja|jenius|flip|sakuku|paypal)\b(.*?)\b(?:dari|from|pakai|via|using)\s+([a-z0-9\-]+(?:\s+[a-z0-9\-]+)?)(?=\s+\d|\s+(?:rp|idr|usd)\b|[,.!?]|$)',
      caseSensitive: false,
    ).firstMatch(lower);
    if (topUp != null) {
      final toName = topUp.group(1)!.trim();
      final fromName = topUp.group(3)!.trim();
      final withoutPair = text.replaceRange(topUp.start, topUp.end, ' ');
      final amount =
          _parseAmount(topUp.group(2) ?? '') ??
          _parseAmount(withoutPair) ??
          _parseAmount(text);
      if (amount != null && amount > 0 && fromName != toName) {
        return {
          'intent': 'transfer',
          'confidence': 0.93,
          'amount': amount,
          'currency': parseCurrencyCode(text) ?? CurrencyService.instance.code,
          'fromAccount': fromName,
          'toAccount': toName,
          'date': _parseDate(text),
        };
      }
    }

    // Cash withdrawal from a named account: "tarik tunai 500rb dari bca",
    // "withdrew 100 from checking". It is a move into the cash account.
    final isWithdraw =
        RegExp(
          r'\b(tarik\s+tunai|ambil\s+tunai|tarik|withdr(?:ew|aw|awal)|cash\s+out)\b',
        ).hasMatch(lower) &&
        !RegExp(r'\b(tabungan|celengan|goal|target)\b').hasMatch(lower);
    if (isWithdraw) {
      final src = RegExp(
        r'\b(?:dari|from|di)\s+([a-z0-9\-]+(?:\s+[a-z0-9\-]+)?)(?=\s+\d|\s+(?:rp|idr|usd)\b|[,.!?]|$)',
        caseSensitive: false,
      ).firstMatch(lower);
      if (src == null) {
        // "tarik tunai 500rb": the money left some account, the chat asks which.
        final amount = _parseAmount(text);
        if (amount != null && amount > 0) {
          return {
            'intent': 'transfer',
            'confidence': 0.9,
            'needsSource': true,
            'amount': amount,
            'currency':
                parseCurrencyCode(text) ?? CurrencyService.instance.code,
            'fromAccount': '',
            'toAccount': tr('Kas', 'Cash').toLowerCase(),
            'date': _parseDate(text),
          };
        }
      }
      if (src != null) {
        final amount = _parseAmount(text.replaceRange(src.start, src.end, ' '));
        final fromName = src.group(1)!.trim();
        final cashName = tr('Kas', 'Cash').toLowerCase();
        if (amount != null && amount > 0 && fromName != cashName) {
          return {
            'intent': 'transfer',
            'confidence': 0.92,
            'amount': amount,
            'currency':
                parseCurrencyCode(text) ?? CurrencyService.instance.code,
            'fromAccount': fromName,
            'toAccount': cashName,
            'date': _parseDate(text),
          };
        }
      }
    }

    final hasTransferCue = RegExp(
      r'\b(transfer|pindah(?:\s+saldo)?|kirim|move)\b',
    ).hasMatch(lower);
    if (!hasTransferCue) return null;

    // Require BOTH source and destination account names so "transfer ke ibu 300rb"
    // still classifies as a normal outgoing expense.
    final pairMatch = RegExp(
      r'\b(?:dari|from)\s+([a-z0-9\s\-]{2,25}?)\s+\b(?:ke|to)\s+([a-z0-9\s\-]{2,25}?)(?=\s+\d|\s+(?:sebesar|rp|idr|usd)\b|[,.!?]|$)',
      caseSensitive: false,
    ).firstMatch(lower);
    if (pairMatch == null) return null;

    final fromName = pairMatch.group(1)!.trim();
    final toName = pairMatch.group(2)!.trim();
    if (fromName.isEmpty || toName.isEmpty) return null;

    final textWithoutPair = text.replaceRange(
      pairMatch.start,
      pairMatch.end,
      ' ',
    );
    final amount = _parseAmount(textWithoutPair) ?? _parseAmount(text);
    if (amount == null || amount <= 0) return null;

    return {
      'intent': 'transfer',
      'confidence': 0.95,
      'amount': amount,
      'currency': parseCurrencyCode(text) ?? CurrencyService.instance.code,
      'fromAccount': fromName,
      'toAccount': toName,
      'date': _parseDate(text),
    };
  }

  /// "transfer ke bca 200rb dari mandiri": the destination comes first. Only a
  /// move between two accounts the person has; "kirim ke ibu 300rb dari bca" is
  /// money paid to someone and stays an ordinary expense.
  Future<Map<String, dynamic>?> _parseTransferToFrom(
    String text,
    String lower,
    String? groupId,
  ) async {
    final m = RegExp(
      r'\b(?:transfer|pindah(?:kan)?(?:\s+saldo)?|kirim|move)\s+(?:saldo\s+|uang\s+|dana\s+)?'
      r'(?:[\d.,]+\s*(?:rb|ribu|k|jt|juta)?\s+)?(?:ke|to)\s+([a-z0-9\-]+(?:\s+[a-z\-]+)?)'
      r'(?:\s+[\d.,]+\s*(?:rb|ribu|k|jt|juta)?)?\s+(?:dari|from)\s+([a-z0-9\-]+(?:\s+[a-z\-]+)?)(?=\s+\d|[,.!?]|$)',
      caseSensitive: false,
    ).firstMatch(lower);
    if (m == null) return null;
    final toName = m.group(1)!.trim();
    final fromName = m.group(2)!.trim();
    if (toName == fromName) return null;
    final amount = _parseAmount(text);
    if (amount == null || amount <= 0) return null;
    try {
      final accounts = (await DBService.instance.getAccounts()).where((a) {
        if (groupId != null) return a.scope == 'group' && a.groupId == groupId;
        return a.scope == 'personal' || a.groupId == null;
      }).toList();
      bool known(String name) => accounts.any((a) {
        final n = a.name.toLowerCase();
        return n == name || n.contains(name) || name.contains(n);
      });
      if (!known(toName) || !known(fromName)) return null;
    } catch (_) {
      return null;
    }
    return {
      'intent': 'transfer',
      'confidence': 0.93,
      'amount': amount,
      'currency': parseCurrencyCode(text) ?? CurrencyService.instance.code,
      'fromAccount': fromName,
      'toAccount': toName,
      'date': _parseDate(text),
    };
  }

  Map<String, dynamic>? _parseGoldCommand(String text, String lower) {
    final hasGoldWord = RegExp(
      r'\b(emas|antam|ubs|galeri\s*24|logam\s*mulia|gold)\b',
    ).hasMatch(lower);
    if (!hasGoldWord) return null;

    final gramMatch = RegExp(
      r'(\d+(?:[.,]\d+)?)\s*(?:gram|gr|g)\b',
      caseSensitive: false,
    ).firstMatch(lower);
    if (gramMatch == null) return null;

    final grams = double.tryParse(gramMatch.group(1)!.replaceAll(',', '.'));
    if (grams == null || grams <= 0) return null;

    final isSell = RegExp(r'\b(jual|sell|sold|cair|cairkan)\b').hasMatch(lower);
    final withoutGrams = text.replaceRange(gramMatch.start, gramMatch.end, ' ');
    final totalValue = _parseAmount(withoutGrams);

    String? brand;
    for (final b in ['antam', 'ubs', 'galeri', 'lotus', 'pegadaian']) {
      if (lower.contains(b)) {
        brand = b;
        break;
      }
    }

    return {
      'intent': 'gold',
      'confidence': 0.94,
      'txType': isSell ? 'sell' : 'buy',
      'grams': grams,
      'totalValue': totalValue,
      'brand': brand,
      'date': _parseDate(text),
    };
  }

  Map<String, dynamic>? _parseRecurringCommand(String text, String lower) {
    final hasRecurringCue = RegExp(
      r'(?:tiap|setiap|every)\s+(?:tanggal\s+\d{1,2}|tgl\s+\d{1,2}|bulan|minggu|tahun|month|week|year|day\s+\d{1,2})|\b(?:monthly|weekly|yearly)\b',
    ).hasMatch(lower);
    if (!hasRecurringCue) return null;

    // Pull out day-of-month first so it is not parsed as currency amount.
    int? dayOfMonth;
    var cleanedForAmount = text;
    final dayMatch = RegExp(
      r'(?:tiap|setiap|every|on)?\s*(?:tanggal|tgl|day)\s*(\d{1,2})',
      caseSensitive: false,
    ).firstMatch(cleanedForAmount);
    if (dayMatch != null) {
      dayOfMonth = int.tryParse(dayMatch.group(1)!);
      cleanedForAmount = cleanedForAmount.replaceRange(
        dayMatch.start,
        dayMatch.end,
        ' ',
      );
    }

    final amount = _parseAmount(cleanedForAmount);
    if (amount == null || amount <= 0) return null;

    var frequency = 'monthly';
    if (RegExp(r'\b(minggu|weekly|week)\b').hasMatch(lower)) {
      frequency = 'weekly';
    } else if (RegExp(r'\b(tahun|yearly|year|tahunan)\b').hasMatch(lower)) {
      frequency = 'yearly';
    }

    final isIncome = RegExp(
      r'\b(gaji|salary|pemasukan|income|terima|dapat|paycheck|kontrakan)\b',
    ).hasMatch(lower);

    var title = cleanedForAmount
        .replaceAll(
          RegExp(
            r'\b(tiap|setiap|every|bulan|minggu|tahun|bulanan|mingguan|tahunan|monthly|weekly|yearly|bayar|tagihan|langganan|pay|tanggal|tgl|sebesar|senilai|seharga|sebanyak|of|on)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'(?:rp|idr|usd|\$)?\s*\d[\d.,]*(?:\s*(?:rb|ribu|k|jt|juta))?',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (title.isEmpty) {
      title = isIncome ? 'Recurring Income' : 'Recurring Bill';
    } else {
      title = title[0].toUpperCase() + title.substring(1);
    }

    final now = DateTime.now();
    DateTime nextDue;
    if (dayOfMonth != null && dayOfMonth >= 1 && dayOfMonth <= 31) {
      final candidate = DateTime(now.year, now.month, dayOfMonth.clamp(1, 28));
      nextDue = candidate.isBefore(DateTime(now.year, now.month, now.day))
          ? DateTime(now.year, now.month + 1, dayOfMonth.clamp(1, 28))
          : candidate;
    } else if (frequency == 'weekly') {
      nextDue = now.add(const Duration(days: 7));
    } else if (frequency == 'yearly') {
      nextDue = DateTime(now.year + 1, now.month, now.day);
    } else {
      nextDue = DateTime(now.year, now.month + 1, now.day);
    }

    return {
      'intent': 'recurring',
      'confidence': 0.92,
      'title': title,
      'amount': amount,
      'txType': isIncome ? 'income' : 'expense',
      'frequency': frequency,
      'nextDueDate': nextDue,
    };
  }

  Map<String, dynamic>? _parseGoalDepositCommand(String text, String lower) {
    final m = RegExp(
      r'\b(?:nabung|tabung|setor|deposit|tambah|isi)\s+(?:untuk\s+|ke\s+)?(?:target|goal)\s+([a-z0-9\s\-]{2,30}?)(?=\s+\d|\s+(?:rp|idr|usd)\b|$)',
      caseSensitive: false,
    ).firstMatch(lower);
    if (m == null) return null;

    final goalName = m.group(1)!.trim();
    final withoutGoal = text.replaceRange(m.start, m.end, ' ');
    final amount = _parseAmount(withoutGoal) ?? _parseAmount(text);
    if (amount == null || amount <= 0 || goalName.isEmpty) return null;

    return {
      'intent': 'goal_action',
      'confidence': 0.93,
      'goalName': goalName,
      'raw': text,
      'amount': amount,
      'currency': parseCurrencyCode(text) ?? CurrencyService.instance.code,
      'date': _parseDate(text),
    };
  }

  Map<String, dynamic>? _parseSplitBillCommand(String text, String lower) {
    final splitMatch = RegExp(
      r'\b(?:bagi\s*(\d{1,2})|ber\s*-?(\d{1,2})|split(?:\s+bill)?\s*(\d{1,2})(?:\s*(?:orang|org|pax|ways|people))?|patungan\s*(\d{1,2})\s*(?:orang|org|pax))\b',
      caseSensitive: false,
    ).firstMatch(lower);
    if (splitMatch == null) return null;

    String? countRaw;
    for (var i = 1; i <= splitMatch.groupCount; i++) {
      final g = splitMatch.group(i);
      if (g != null && g.isNotEmpty) {
        countRaw = g;
        break;
      }
    }
    final peopleCount = int.tryParse(countRaw ?? '0') ?? 0;
    if (peopleCount < 2 || peopleCount > 30) return null;

    final cleaned = text.replaceRange(splitMatch.start, splitMatch.end, ' ');
    final total = _parseAmount(cleaned);
    if (total == null || total <= 0) return null;

    return {
      'intent': 'split_bill',
      'confidence': 0.93,
      'totalAmount': total,
      'peopleCount': peopleCount,
      'shareAmount': total / peopleCount,
      'currency': parseCurrencyCode(text) ?? CurrencyService.instance.code,
      'date': _parseDate(text),
      'raw': text,
    };
  }

  Map<String, dynamic>? _parseBalanceSyncCommand(String text, String lower) {
    final normalized = lower.replaceAll(RegExp(r'[?!]'), ' ').trim();
    final hasSaldoWord = RegExp(r'\b(saldo|balance)\b').hasMatch(normalized);
    if (!hasSaldoWord) return null;

    final amount = _parseAmount(text);
    if (amount == null || amount < 0) return null;

    String? accountName;
    final m1 = RegExp(
      r'^(?:update|koreksi|sesuaikan|atur|set|ganti|ubah|reconcile)?\s*(?:saldo|balance)\s+(?:di\s+|akun\s+|rekening\s+|dompet\s+|of\s+|for\s+)?([a-z0-9\s\-]+?)\s*(?:sekarang|saat\s+ini|jadi|menjadi|ke|tinggal|is\s+now|now|is|to|=|:)?\s*(?:rp\.?\s*)?\d',
      caseSensitive: false,
    ).firstMatch(normalized);
    if (m1 != null) {
      accountName = (m1.group(1) ?? '').trim();
    } else {
      final m2 = RegExp(
        r'^([a-z0-9\s\-]+?)\s+(?:saldo|balance)\s*(?:sekarang|is\s+now|now|is|to|=)?\s*(?:rp\.?\s*)?\d',
        caseSensitive: false,
      ).firstMatch(normalized);
      if (m2 != null) {
        accountName = (m2.group(1) ?? '').trim();
      }
    }

    if (accountName == null || accountName.isEmpty) return null;
    accountName = accountName
        .replaceAll(
          RegExp(
            r'\b(sekarang|saat ini|jadi|menjadi|tinggal|now|is|to|akun|rekening)\b',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (accountName.isEmpty) return null;

    return {
      'intent': 'balance_sync',
      'confidence': 0.94,
      'accountName': accountName,
      'targetBalance': amount,
      'currency': parseCurrencyCode(text) ?? CurrencyService.instance.code,
      'date': _parseDate(text),
    };
  }

  /// Parses compound "expense + partial IOU/reimburse" thoughts in one turn,
  /// e.g. `"servis motor 450rb tapi 150rb ditalangin Andi"` or
  /// `"makan 120rb, 40rb talangin Budi"`.
  Map<String, dynamic>? _parseCompoundExpenseIouCommand(
    String text,
    String lower,
  ) {
    final m = RegExp(
      r'^(.+?)\s*(?:,|\btapi(?:nya)?\b|\bnamun\b|\bbut\b)\s*(.+)$',
      caseSensitive: false,
    ).firstMatch(text.trim());
    if (m == null) return null;

    final left = m.group(1)!.trim();
    final right = m.group(2)!.trim();
    final rightLow = right.toLowerCase();

    final isPayableClause = RegExp(
      r'\b(?:ditalangin|ditalangi|dibayarin|dibayar\s+dulu\s+(?:oleh|sama)|ditanggung\s+dulu\s+(?:oleh|sama))\b',
    ).hasMatch(rightLow);
    final isRecvClause = RegExp(
      r'\b(?:talangin|talangi|nalangin|bayarin|patungan|reimburs\w*|punya\s+[a-z])\b',
    ).hasMatch(rightLow);
    if (!isPayableClause && !isRecvClause) return null;

    final totalAmount = _parseAmount(left);
    final iouAmount = _parseAmount(right);
    if (totalAmount == null ||
        iouAmount == null ||
        totalAmount <= 0 ||
        iouAmount <= 0 ||
        iouAmount >= totalAmount) {
      return null;
    }

    String person = '';
    final personMatch = RegExp(
      r'\b(?:ditalangin|ditalangi|dibayarin|talangin|talangi|nalangin|bayarin|patungan|reimburs\w*|punya|sama|oleh|ke|for|by)\s+([a-z][a-z0-9\-]{1,20})',
      caseSensitive: false,
    ).firstMatch(rightLow);
    const ignore = {'aku', 'saya', 'gue', 'gw', 'dulu', 'aja', 'rp', 'idr'};
    if (personMatch != null) {
      final cand = personMatch.group(1)!.trim();
      if (cand.isNotEmpty && !ignore.contains(cand)) {
        person = cand[0].toUpperCase() + cand.substring(1);
      }
    }
    if (person.isEmpty && RegExp(r'\breimburs\w*\b').hasMatch(rightLow)) {
      person = tr('Kantor / Reimburse', 'Office / Reimburse');
    } else if (person.isEmpty) {
      person = tr('Teman', 'Friend');
    }

    return {
      'intent': 'compound_expense_iou',
      'confidence': 0.91,
      'direction': isPayableClause ? 'payable' : 'receivable',
      'totalAmount': totalAmount,
      'iouAmount': iouAmount,
      'person': person,
      'expenseClause': left,
      'currency': parseCurrencyCode(text) ?? CurrencyService.instance.code,
      'date': _parseDate(text),
      'raw': text,
    };
  }

  Map<String, dynamic>? _parseIouCreateCommand(String text, String lower) {
    final owesMe = RegExp(
      r'\b([a-z][a-z\-]{1,20})\s+owes\s+me\b',
    ).firstMatch(lower);
    final iOwe = RegExp(
      r'\bi\s+owe\s+([a-z][a-z\-]{1,20})\b',
    ).firstMatch(lower);
    // "budi pinjam 200rb": the name comes first, so Budi is the one who
    // borrowed. "pinjam 200rb ke budi" (a lender after the amount) is me.
    final nameBorrows = RegExp(
      r'^\s*([a-z][a-z\-]{1,20})\s+(?:pinjam|pinjem|minjam|minjem|hutang|utang|ngutang|berhutang)\b',
    ).firstMatch(lower);
    const notNames = {
      'aku',
      'saya',
      'gue',
      'gw',
      'gua',
      'kita',
      'kami',
      'mau',
      'lagi',
      'bayar',
      'lunasi',
      'ada',
      'punya',
      'minta',
      'bisa',
      'boleh',
      'cuma',
      'tadi',
      'kemarin',
      'barusan',
      'baru',
      'tolong',
      'dong',
      'masih',
      'sudah',
      'udah',
      'belum',
      'jangan',
      'i',
      'we',
      'cek',
      'catat',
      'tambah',
      'ingin',
      'pengen',
    };
    final borrower =
        nameBorrows != null &&
            !notNames.contains(nameBorrows.group(1)) &&
            !RegExp(r'\b(?:ke|dari|sama|from|to)\s+[a-z]').hasMatch(lower)
        ? nameBorrows.group(1)
        : null;
    final isReceivable =
        owesMe != null ||
        borrower != null ||
        RegExp(
          r'\b(talangin|talangi|nalangin|bayarin|pinjamin|pinjami|pinjemin|pinjemi|minjemin|minjamin|minjami|minjamkan|meminjamkan|ngutangin|ngutangi|utangin|kasbon|reimburs\w*|spotted|lent)\b',
        ).hasMatch(lower);
    final isPayable =
        borrower == null &&
        (iOwe != null ||
            RegExp(
              r'\b(hutang|utang|ngutang|berhutang|pinjam|pinjem|minjam|minjem|borrowed)\b',
            ).hasMatch(lower));
    if (!isReceivable && !isPayable) return null;

    final amount = _parseAmount(text);
    if (amount == null || amount <= 0) return null;

    final direction = isReceivable ? 'receivable' : 'payable';
    String person = '';

    final explicitPerson = RegExp(
      r'\b(?:talangin|talangi|nalangin|bayarin|pinjamin|pinjami|pinjemin|pinjemi|minjemin|minjamin|minjami|minjamkan|meminjamkan|ngutangin|ngutangi|utangin|kasbon|hutang(?:\s+ke|\s+sama)?|utang(?:\s+ke|\s+sama)?|ngutang(?:\s+ke|\s+sama)?|(?:pinjam|pinjem|minjam|minjem)(?:\s+dari|\s+ke|\s+sama)?|spotted|lent|borrowed\s+from|reimburs\w*(?:\s+ke|\s+dari|\s+for|\s+to)?)\s+([a-z][a-z0-9\-]{1,20})',
      caseSensitive: false,
    ).firstMatch(lower);

    const stopWords = {
      'makan',
      'minum',
      'kopi',
      'uang',
      'duit',
      'duid',
      'buat',
      'untuk',
      'ke',
      'dari',
      'sama',
      'rp',
      'idr',
      'pakai',
      'pake',
      'via',
      'di',
      'tim',
    };

    if (borrower != null) {
      person = borrower[0].toUpperCase() + borrower.substring(1);
    } else if (owesMe != null && !isPayable) {
      final c = owesMe.group(1)!;
      person = c[0].toUpperCase() + c.substring(1);
    } else if (iOwe != null && !isReceivable) {
      final c = iOwe.group(1)!;
      person = c[0].toUpperCase() + c.substring(1);
    } else if (explicitPerson != null) {
      final candidate = (explicitPerson.group(1) ?? '').trim();
      if (candidate.isNotEmpty && !stopWords.contains(candidate)) {
        person = candidate[0].toUpperCase() + candidate.substring(1);
      }
    }
    if (person.isEmpty) {
      // "pinjam 50rb dari rudi", "talangin 30rb ke budi": the name comes after
      // the amount, so look for a preposition followed by a name.
      final afterAmount = RegExp(
        r'\b(?:dari|sama|ke|from|to)\s+([a-z][a-z0-9\-]{1,20})',
        caseSensitive: false,
      ).firstMatch(lower);
      final candidate = (afterAmount?.group(1) ?? '').trim();
      if (candidate.isNotEmpty && !stopWords.contains(candidate)) {
        person = candidate[0].toUpperCase() + candidate.substring(1);
      }
    }
    if (person.isEmpty && RegExp(r'\breimburs\w*\b').hasMatch(lower)) {
      person = tr('Kantor / Reimburse', 'Office / Reimburse');
    } else if (person.isEmpty) {
      person = isReceivable
          ? tr('Teman', 'Friend')
          : tr('Pemberi pinjaman', 'Lender');
    }

    return {
      'intent': 'iou_create',
      'confidence': 0.92,
      'direction': direction,
      'person': person,
      'amount': amount,
      'currency': parseCurrencyCode(text) ?? CurrencyService.instance.code,
      'date': _parseDate(text),
      'raw': text,
    };
  }

  Map<String, dynamic>? _parseIouSettleCommand(String text, String lower) {
    // "aku bayar utang ke budi" is the same as "bayar utang ke budi".
    final normalized = lower
        .replaceAll(RegExp(r'[?!.]'), ' ')
        .trim()
        .replaceFirst(RegExp(r'^(?:aku|saya|gue|gw|i)\s+'), '');
    if (normalized.isEmpty) return null;

    String? personRaw;
    final paidBackMatch = RegExp(
      r'^(.+?)\s+(?:(?:udah|sudah|telah)\s+(?:bayar|lunas|balikin|balik|transfer|cair|dibayar|settled|paid(?:\s+back)?)|(?:(?:udah|sudah|telah)\s+)?bayar\s+(?:hutang|utang)|paid\s+me(?:\s+back)?|repaid(?:\s+me)?)\b',
      caseSensitive: false,
    ).firstMatch(normalized);
    final verbFirstMatch = RegExp(
      r'^(?:lunas(?:in)?|pelunasan|settle|tandai\s+lunas|bayar\s+(?:hutang|utang)(?:\s+ke)?|paid\s+back|pay\s+back|repaid|terima\s+bayaran(?:\s+dari)?)\s+(?:piutang\s+|talangan\s+|reimburse\s+)?(.+?)(?:\s+(?:pakai|ke|via)\s+[a-z0-9]+)?$',
      caseSensitive: false,
    ).firstMatch(normalized);

    if (paidBackMatch != null) {
      personRaw = (paidBackMatch.group(1) ?? '').trim();
    } else if (verbFirstMatch != null) {
      personRaw = (verbFirstMatch.group(1) ?? '').trim();
    } else {
      return null;
    }

    personRaw = personRaw
        .replaceAll(
          RegExp(
            r'\b(reimburse|piutang|talangan|hutang|utang|kasbon|ke|dari|si)\b',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    personRaw = personRaw
        .replaceAll(
          RegExp(r'\b(?:rp\s*)?\d[\d.,]*\s*(?:rb|ribu|k|jt|juta)?\b'),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (personRaw.isEmpty && verbFirstMatch != null) {
      // "bayar hutang 100rb ke budi": the amount sits before the name, so the
      // "ke budi" tail was taken for a payment account. Read it as the person.
      final whole = RegExp(
        r'^(?:lunas(?:in)?|pelunasan|settle|tandai\s+lunas|bayar\s+(?:hutang|utang)(?:\s+ke)?|paid\s+back|pay\s+back|repaid|terima\s+bayaran(?:\s+dari)?)\s+(?:piutang\s+|talangan\s+|reimburse\s+)?(.+)$',
        caseSensitive: false,
      ).firstMatch(normalized);
      personRaw = (whole?.group(1) ?? '')
          .replaceAll(
            RegExp(r'\b(?:rp\s*)?\d[\d.,]*\s*(?:rb|ribu|k|jt|juta)?\b'),
            ' ',
          )
          .replaceAll(
            RegExp(
              r'\b(reimburse|piutang|talangan|hutang|utang|kasbon|ke|dari|si)\b',
            ),
            ' ',
          )
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
    }
    if (personRaw.isEmpty && RegExp(r'\breimburs\w*\b').hasMatch(normalized)) {
      personRaw = 'kantor';
    }
    if (personRaw.isEmpty) return null;

    final partialAmount = _parseAmount(text);
    return {
      'intent': 'iou_settle',
      'confidence': 0.91,
      'person': personRaw,
      'amount': partialAmount,
      'raw': text,
    };
  }

  Map<String, dynamic>? _parseInstallmentCreateCommand(
    String text,
    String lower,
  ) {
    final hasCue = RegExp(
      r'\b(cicilan|paylater|spaylater|gopaylater|kredivo|akulaku|atome|installment)\b',
    ).hasMatch(lower);
    if (!hasCue) return null;

    // Require tenor ("x 6 bln", "6 bulan", "12 months", "x 3")
    final tenorMatch = RegExp(
      r'(?:x|\*|selama|tenor|for)?\s*(\d{1,2})\s*(?:bln|bulan|months?|kali)\b|\bx\s*(\d{1,2})\b',
      caseSensitive: false,
    ).firstMatch(lower);
    if (tenorMatch == null) return null;

    final rawMonths = tenorMatch.group(1) ?? tenorMatch.group(2) ?? '0';
    final totalMonths = int.tryParse(rawMonths) ?? 0;
    if (totalMonths < 2 || totalMonths > 60) return null;

    final cleanedForAmount = text.replaceRange(
      tenorMatch.start,
      tenorMatch.end,
      ' ',
    );
    final monthlyAmount = _parseAmount(cleanedForAmount);
    if (monthlyAmount == null || monthlyAmount <= 0) return null;

    String? provider;
    if (lower.contains('spaylater') || lower.contains('shopee')) {
      provider = 'SPayLater';
    } else if (lower.contains('gopaylater')) {
      provider = 'GoPayLater';
    } else if (lower.contains('kredivo')) {
      provider = 'Kredivo';
    } else if (lower.contains('akulaku')) {
      provider = 'Akulaku';
    } else if (lower.contains('atome')) {
      provider = 'Atome';
    } else if (lower.contains('paylater')) {
      provider = 'PayLater';
    }

    var title = cleanedForAmount
        .replaceAll(
          RegExp(
            r'\b(cicilan|paylater|spaylater|gopaylater|kredivo|akulaku|atome|installment|pakai|pake|via|dari|from)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(
          RegExp(
            r'(?:rp|idr|usd|\$)?\s*\d[\d.,]*(?:\s*(?:rb|ribu|k|jt|juta))?',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        // "tambah cicilan hp" is a command, not part of the name.
        .replaceFirst(
          RegExp(
            r'^(?:tambah(?:in|kan)?|catat(?:kan)?|add|buat(?:kan)?|bikin|input|new|baru)\s+',
            caseSensitive: false,
          ),
          '',
        );
    if (title.isEmpty) {
      title = provider ?? tr('Cicilan', 'Installment');
    }

    return {
      'intent': 'installment_create',
      'confidence': 0.93,
      'title': title,
      'provider': provider,
      'monthlyAmount': monthlyAmount,
      'totalMonths': totalMonths,
      'currency': parseCurrencyCode(text) ?? CurrencyService.instance.code,
      'date': _parseDate(text),
      'raw': text,
    };
  }

  Map<String, dynamic>? _parseInstallmentPayCommand(String text, String lower) {
    final normalized = lower.replaceAll(RegExp(r'[?!.]'), ' ').trim();
    if (!RegExp(r'\b(bayar|lunasi|settle|pay)\b').hasMatch(normalized)) {
      return null;
    }
    if (!RegExp(
      r'\b(cicilan|paylater|spaylater|gopaylater|kredivo|akulaku|atome|installment)\b',
    ).hasMatch(normalized)) {
      return null;
    }

    final target = normalized
        .replaceAll(
          RegExp(
            r'\b(bayar|lunasi|settle|pay|cicilan|installment|bulan ini|this month|ke-\d+|pakai|via|dari|from)\b',
          ),
          ' ',
        )
        // An amount in the sentence is not part of the plan's name.
        .replaceAll(
          RegExp(
            r'(?:rp|idr|usd|\$)?\s*\d[\d.,]*(?:\s*(?:rb|ribu|k|jt|juta))?',
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    return {
      'intent': 'installment_pay',
      'confidence': 0.91,
      'target': target,
      // Lets Chat record a plain expense when no tracked plan matches.
      'amount': _parseAmount(text),
      'raw': text,
    };
  }
}

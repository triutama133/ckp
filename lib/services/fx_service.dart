import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'currency_service.dart';

/// "US$5 became Rp 82.000": what a foreign amount turned into.
class FxConversion {
  const FxConversion({
    required this.fromAmount,
    required this.fromCurrency,
    required this.toAmount,
    required this.toCurrency,
    required this.rate,
    required this.approximate,
  });

  final double fromAmount;
  final String fromCurrency;
  final double toAmount;
  final String toCurrency;

  /// How many [toCurrency] one unit of [fromCurrency] is worth.
  final double rate;

  /// True when the rate is the built-in starting guess, never set by the
  /// person or refreshed from the internet.
  final bool approximate;
}

/// Where a currency's rate came from.
enum FxSource { builtIn, manual, refreshed }

/// What the optional "refresh rates" button did.
enum FxRefresh { ok, failed }

/// Exchange rates for the foreign amounts people write ("kopi 5 usd").
///
/// Every rate is stored as "how many of this currency make 1 USD", so any
/// currency converts to any other. The person can type a rate for the day, or
/// press "refresh" to fetch today's from a free public service. Nothing runs in
/// the background: the app works offline and sends nothing on its own.
///
/// A rate is kept with its date, so an entry for last week uses last week's rate
/// when one was saved then.
class FxService {
  FxService({http.Client? client}) : _client = client;

  static final FxService instance = FxService();

  static const _prefKey = 'fx_rates_v1';
  static const refreshUrl = 'https://open.er-api.com/v6/latest/USD';

  /// A rough starting point so converting works on day one. The screens say so
  /// until the person sets a rate or refreshes.
  static const Map<String, double> builtInPerUsd = {
    'USD': 1,
    'IDR': 16400,
    'EUR': 0.86,
    'GBP': 0.75,
    'SGD': 1.29,
    'MYR': 4.2,
    'AUD': 1.5,
    'JPY': 150,
  };

  final http.Client? _client;

  final Map<String, double> _perUsd = Map.of(builtInPerUsd);
  final Map<String, FxSource> _source = {
    for (final c in builtInPerUsd.keys) c: FxSource.builtIn,
  };

  /// A rate typed by hand remembers what it was typed against ("1 EUR = 20000
  /// IDR"), so refreshing the other currency does not change what was typed.
  final Map<String, (String, double)> _anchor = {};

  /// code -> [(day, perUsd)], oldest first.
  final Map<String, List<(DateTime, double)>> _history = {};
  DateTime? _refreshedAt;

  DateTime? get refreshedAt => _refreshedAt;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_prefKey);
    _perUsd
      ..clear()
      ..addAll(builtInPerUsd);
    _source
      ..clear()
      ..addAll({for (final c in builtInPerUsd.keys) c: FxSource.builtIn});
    _history.clear();
    _anchor.clear();
    _refreshedAt = null;
    if (raw == null || raw.isEmpty) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      for (final e in (j['perUsd'] as Map<String, dynamic>).entries) {
        final v = (e.value as num).toDouble();
        if (v > 0) _perUsd[e.key] = v;
      }
      for (final e in (j['source'] as Map<String, dynamic>).entries) {
        _source[e.key] = FxSource.values.firstWhere(
          (s) => s.name == e.value,
          orElse: () => FxSource.builtIn,
        );
      }
      for (final e in (j['history'] as Map<String, dynamic>).entries) {
        _history[e.key] = [
          for (final p in e.value as List)
            (DateTime.parse(p[0] as String), (p[1] as num).toDouble()),
        ];
      }
      for (final e in ((j['anchor'] as Map<String, dynamic>?) ?? {}).entries) {
        _anchor[e.key] = (e.value[0] as String, (e.value[1] as num).toDouble());
      }
      final at = j['refreshedAt'] as String?;
      _refreshedAt = at == null ? null : DateTime.parse(at);
    } catch (_) {
      // A damaged save falls back to the built-in rates.
    }
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _prefKey,
      jsonEncode({
        'perUsd': _perUsd,
        'source': {for (final e in _source.entries) e.key: e.value.name},
        'history': {
          for (final e in _history.entries)
            e.key: [
              for (final p in e.value) [_day(p.$1).toIso8601String(), p.$2],
            ],
        },
        'anchor': {
          for (final e in _anchor.entries) e.key: [e.value.$1, e.value.$2],
        },
        'refreshedAt': _refreshedAt?.toIso8601String(),
      }),
    );
  }

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  bool knows(String code) => _perUsd.containsKey(code.toUpperCase());

  FxSource sourceOf(String code) =>
      _source[code.toUpperCase()] ?? FxSource.builtIn;

  /// How many [to] one unit of [from] is worth, on [on] (today by default), or
  /// null when either currency is unknown.
  double? rate(String from, String to, {DateTime? on}) {
    final f = from.toUpperCase();
    final t = to.toUpperCase();
    if (f == t) return 1;
    final pf = _perUsdOn(f, on);
    final pt = _perUsdOn(t, on);
    if (pf == null || pt == null) return null;
    return pt / pf;
  }

  double? _perUsdOn(String code, DateTime? on) {
    final now = _perUsd[code];
    if (now == null) return null;
    final points = _history[code];
    if (on == null || points == null || points.isEmpty) return now;
    final day = _day(on);
    // The latest rate saved on or before that day; before the first one saved,
    // the first one is the best we have.
    (DateTime, double)? best;
    for (final p in points) {
      if (!p.$1.isAfter(day)) best = p;
    }
    // After the last saved point the current rate applies.
    return best?.$2 ?? points.first.$2;
  }

  /// Converts [amount] of [from] into [to] on [on], or null when no rate is
  /// known. The result is rounded to what [to] shows (Rp 0 decimals, $ 2).
  FxConversion? convert(double amount, String from, String to, {DateTime? on}) {
    final r = rate(from, to, on: on);
    if (r == null) return null;
    final digits = CurrencySpec.byCode(to).decimalDigits;
    final factor = _pow10(digits);
    final converted = (amount * r * factor).round() / factor;
    return FxConversion(
      fromAmount: amount,
      fromCurrency: from.toUpperCase(),
      toAmount: converted,
      toCurrency: to.toUpperCase(),
      rate: r,
      approximate:
          sourceOf(from) == FxSource.builtIn ||
          sourceOf(to) == FxSource.builtIn,
    );
  }

  static double _pow10(int n) {
    var v = 1.0;
    for (var i = 0; i < n; i++) {
      v *= 10;
    }
    return v;
  }

  /// "1 [code] = [perUnit] [to]": the person's own rate, from [on] (today).
  Future<bool> setRate(
    String code,
    double perUnit,
    String to, {
    DateTime? on,
  }) async {
    final c = code.toUpperCase();
    final t = to.toUpperCase();
    if (c == t || perUnit <= 0 || perUnit.isNaN || perUnit.isInfinite) {
      return false;
    }
    final perUsdTo = _perUsd[t];
    if (perUsdTo == null || !_perUsd.containsKey(c)) return false;
    // 1 c = perUnit t  =>  1 USD = perUsdTo t = perUsdTo / perUnit c.
    final value = perUsdTo / perUnit;
    _perUsd[c] = value;
    _source[c] = FxSource.manual;
    _anchor[c] = (t, perUnit);
    _remember(c, value, on ?? DateTime.now());
    await _save();
    return true;
  }

  void _remember(String code, double perUsd, DateTime day) {
    final list = _history.putIfAbsent(code, () => []);
    final d = _day(day);
    list.removeWhere((p) => p.$1 == d);
    list.add((d, perUsd));
    list.sort((a, b) => a.$1.compareTo(b.$1));
    if (list.length > 400) list.removeRange(0, list.length - 400);
  }

  /// Fetches today's rates for the supported currencies. A rate the person set
  /// by hand today is kept.
  Future<FxRefresh> refresh({DateTime? now}) async {
    final today = _day(now ?? DateTime.now());
    final client = _client ?? http.Client();
    try {
      final res = await client
          .get(Uri.parse(refreshUrl))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return FxRefresh.failed;
      final rates =
          (jsonDecode(res.body) as Map<String, dynamic>)['rates']
              as Map<String, dynamic>?;
      if (rates == null) return FxRefresh.failed;
      var got = 0;
      final kept = <String>[];
      for (final code in builtInPerUsd.keys) {
        final keepsMine =
            _source[code] == FxSource.manual &&
            _anchor.containsKey(code) &&
            (_history[code]?.any((p) => p.$1 == today) ?? false);
        if (keepsMine) {
          kept.add(code);
          continue;
        }
        final v = rates[code];
        if (v is! num || v <= 0) continue;
        _perUsd[code] = v.toDouble();
        _source[code] = FxSource.refreshed;
        _anchor.remove(code);
        _remember(code, v.toDouble(), today);
        got++;
      }
      // What was typed today stays exactly as typed, whatever the other side
      // of it just became.
      for (final code in kept) {
        final (to, perUnit) = _anchor[code]!;
        final toPerUsd = _perUsd[to];
        if (toPerUsd == null) continue;
        _perUsd[code] = toPerUsd / perUnit;
        _remember(code, _perUsd[code]!, today);
      }
      if (got == 0) return FxRefresh.failed;
      _refreshedAt = now ?? DateTime.now();
      await _save();
      return FxRefresh.ok;
    } catch (_) {
      return FxRefresh.failed;
    } finally {
      if (_client == null) client.close();
    }
  }
}

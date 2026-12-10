import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Display and formatting definition for a currency supported by CoinVlo.
@immutable
class CurrencySpec {
  final String code;
  final String symbol;
  final String numberLocale;
  final int decimalDigits;
  final String name;

  const CurrencySpec({
    required this.code,
    required this.symbol,
    required this.numberLocale,
    required this.decimalDigits,
    required this.name,
  });

  static const idr = CurrencySpec(
    code: 'IDR',
    symbol: 'Rp ',
    numberLocale: 'id',
    decimalDigits: 0,
    name: 'Indonesian Rupiah',
  );

  static const usd = CurrencySpec(
    code: 'USD',
    symbol: r'$',
    numberLocale: 'en_US',
    decimalDigits: 2,
    name: 'US Dollar',
  );

  static const eur = CurrencySpec(
    code: 'EUR',
    symbol: '€',
    numberLocale: 'en_US',
    decimalDigits: 2,
    name: 'Euro',
  );

  static const gbp = CurrencySpec(
    code: 'GBP',
    symbol: '£',
    numberLocale: 'en_GB',
    decimalDigits: 2,
    name: 'British Pound',
  );

  static const sgd = CurrencySpec(
    code: 'SGD',
    symbol: 'S\$',
    numberLocale: 'en_SG',
    decimalDigits: 2,
    name: 'Singapore Dollar',
  );

  static const myr = CurrencySpec(
    code: 'MYR',
    symbol: 'RM ',
    numberLocale: 'en_MY',
    decimalDigits: 2,
    name: 'Malaysian Ringgit',
  );

  static const aud = CurrencySpec(
    code: 'AUD',
    symbol: 'A\$',
    numberLocale: 'en_AU',
    decimalDigits: 2,
    name: 'Australian Dollar',
  );

  static const jpy = CurrencySpec(
    code: 'JPY',
    symbol: '¥',
    numberLocale: 'ja_JP',
    decimalDigits: 0,
    name: 'Japanese Yen',
  );

  static const List<CurrencySpec> supported = [
    idr,
    usd,
    eur,
    gbp,
    sgd,
    myr,
    aud,
    jpy,
  ];

  /// A believable first "emergency fund" target for a brand-new user whose
  /// income history isn't known yet (about 3 months of a modest budget).
  double get starterEmergencyTarget {
    switch (code) {
      case 'IDR':
        return 18000000;
      case 'JPY':
        return 600000;
      default:
        return 3000;
    }
  }

  static CurrencySpec byCode(String? code) {
    final normalized = code?.trim().toUpperCase();
    for (final s in supported) {
      if (s.code == normalized) return s;
    }
    return idr;
  }
}

/// Manages the active display currency preference across the app.
class CurrencyService {
  CurrencyService._();
  static final CurrencyService instance = CurrencyService._();

  static const _prefKey = 'app_currency';

  /// Defaults to [CurrencySpec.idr] before [load] runs for deterministic tests.
  final ValueNotifier<CurrencySpec> spec = ValueNotifier(CurrencySpec.idr);

  String get code => spec.value.code;
  String get symbol => spec.value.symbol;

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefKey);
    if (saved != null && saved.isNotEmpty) {
      spec.value = CurrencySpec.byCode(saved);
      return;
    }
    // Auto-select sensible currency for first-time global launches based on OS.
    final osCountry =
        WidgetsBinding.instance.platformDispatcher.locale.countryCode
            ?.toUpperCase() ??
        '';
    final osLang = WidgetsBinding
        .instance
        .platformDispatcher
        .locale
        .languageCode
        .toLowerCase();
    if (osLang == 'id' || osCountry == 'ID') {
      spec.value = CurrencySpec.idr;
    } else if (osCountry == 'SG') {
      spec.value = CurrencySpec.sgd;
    } else if (osCountry == 'MY') {
      spec.value = CurrencySpec.myr;
    } else if (osCountry == 'GB') {
      spec.value = CurrencySpec.gbp;
    } else if (osCountry == 'AU') {
      spec.value = CurrencySpec.aud;
    } else if (osCountry == 'JP') {
      spec.value = CurrencySpec.jpy;
    } else {
      spec.value = CurrencySpec.usd;
    }
  }

  Future<void> setCurrency(String code) async {
    final next = CurrencySpec.byCode(code);
    spec.value = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, next.code);
  }
}

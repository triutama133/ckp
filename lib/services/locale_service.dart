import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// App display language preference: follow OS (`system`), English (`en`),
/// or Bahasa Indonesia (`id`).
enum AppLanguage { system, en, id }

/// Holds the active UI language and notifies listeners when changed.
class LocaleService {
  LocaleService._();
  static final LocaleService instance = LocaleService._();

  static const _prefKey = 'app_language';

  /// Defaults to [AppLanguage.id] until [load] runs so existing headless tests
  /// stay deterministic unless a test or live device opts in.
  final ValueNotifier<AppLanguage> choice = ValueNotifier(AppLanguage.id);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    choice.value = appLanguageFromName(
      prefs.getString(_prefKey),
      fallback: AppLanguage.system,
    );
  }

  Future<void> set(AppLanguage value) async {
    choice.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, value.name);
  }

  String get languageCode {
    switch (choice.value) {
      case AppLanguage.en:
        return 'en';
      case AppLanguage.id:
        return 'id';
      case AppLanguage.system:
        final osLang =
            WidgetsBinding.instance.platformDispatcher.locale.languageCode;
        return osLang == 'id' ? 'id' : 'en';
    }
  }

  bool get isIndonesian => languageCode == 'id';
  bool get isEnglish => !isIndonesian;

  /// Locale passed to [MaterialApp.router]; `null` lets Flutter match the OS
  /// within `supportedLocales`.
  Locale? get materialLocale => switch (choice.value) {
    AppLanguage.system => null,
    AppLanguage.en => const Locale('en'),
    AppLanguage.id => const Locale('id'),
  };

  String get dateLocale => isIndonesian ? 'id' : 'en_US';

  String tr(String idText, String enText) => isIndonesian ? idText : enText;
}

/// "1 day", "3 days": English wording for a count (Indonesian does not
/// change with the number, so the Indonesian side never needs this).
String enCount(num n, String one, [String? many]) =>
    '$n ${n == 1 ? one : (many ?? '${one}s')}';

/// Top-level convenience helper for concise bilingual copy.
String tr(String idText, String enText) =>
    LocaleService.instance.tr(idText, enText);

/// The parser names periods in Indonesian ("bulan ini"); show them in the
/// language the app is set to. Anything else (a date such as 09/12/2026) is
/// returned as it is.
String localizedPeriodLabel(String label) {
  switch (label.trim().toLowerCase()) {
    case 'hari ini':
      return tr('hari ini', 'today');
    case 'kemarin':
      return tr('kemarin', 'yesterday');
    case 'minggu ini':
      return tr('minggu ini', 'this week');
    case 'bulan ini':
      return tr('bulan ini', 'this month');
    case 'bulan lalu':
      return tr('bulan lalu', 'last month');
    default:
      return label;
  }
}

/// Formats [date] using [pattern] in the active app locale, falling back cleanly
/// if date symbol data has not been initialized in an isolated unit test.
String formatLocalizedDate(DateTime date, String pattern) {
  final locale = LocaleService.instance.dateLocale;
  try {
    return DateFormat(pattern, locale).format(date);
  } catch (_) {
    try {
      return DateFormat(pattern).format(date);
    } catch (_) {
      return '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    }
  }
}

AppLanguage appLanguageFromName(
  String? name, {
  AppLanguage fallback = AppLanguage.system,
}) {
  for (final l in AppLanguage.values) {
    if (l.name == name) return l;
  }
  return fallback;
}

String appLanguageLabel(AppLanguage lang) => switch (lang) {
  AppLanguage.system => tr('Otomatis', 'Auto'),
  AppLanguage.en => 'English',
  AppLanguage.id => 'Indonesia',
};

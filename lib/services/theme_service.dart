import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Light, dark, or follow the phone ("Otomatis"). The choice is remembered and
/// the whole app restyles at once.
class ThemeService {
  ThemeService._();
  static final ThemeService instance = ThemeService._();

  static const _prefKey = 'theme_mode';

  final ValueNotifier<ThemeMode> mode = ValueNotifier(ThemeMode.system);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    mode.value = themeModeFromName(prefs.getString(_prefKey));
  }

  Future<void> set(ThemeMode value) async {
    mode.value = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, value.name);
  }
}

/// Reads a saved name back; anything unknown means "Otomatis".
ThemeMode themeModeFromName(String? name) {
  for (final m in ThemeMode.values) {
    if (m.name == name) return m;
  }
  return ThemeMode.system;
}

String themeModeLabel(ThemeMode m) => switch (m) {
  ThemeMode.system => tr('Otomatis', 'Auto'),
  ThemeMode.light => tr('Terang', 'Light'),
  ThemeMode.dark => tr('Gelap', 'Dark'),
};

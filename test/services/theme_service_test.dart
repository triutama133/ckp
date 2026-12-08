import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/theme_service.dart';

void main() {
  test('unknown or missing names mean Otomatis', () {
    expect(themeModeFromName(null), ThemeMode.system);
    expect(themeModeFromName('blue'), ThemeMode.system);
    expect(themeModeFromName('dark'), ThemeMode.dark);
    expect(themeModeFromName('light'), ThemeMode.light);
  });

  test('the choice is applied at once and remembered', () async {
    SharedPreferences.setMockInitialValues({});
    await ThemeService.instance.load();
    expect(ThemeService.instance.mode.value, ThemeMode.system);

    final seen = <ThemeMode>[];
    void listener() => seen.add(ThemeService.instance.mode.value);
    ThemeService.instance.mode.addListener(listener);

    await ThemeService.instance.set(ThemeMode.dark);
    expect(seen, [ThemeMode.dark]);

    ThemeService.instance.mode.value = ThemeMode.system;
    await ThemeService.instance.load();
    expect(ThemeService.instance.mode.value, ThemeMode.dark);
    ThemeService.instance.mode.removeListener(listener);
  });

  test('labels are plain Indonesian', () {
    expect(themeModeLabel(ThemeMode.system), 'Otomatis');
    expect(themeModeLabel(ThemeMode.light), 'Terang');
    expect(themeModeLabel(ThemeMode.dark), 'Gelap');
  });
}

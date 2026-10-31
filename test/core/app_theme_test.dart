import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';

void main() {
  test('dark theme carries the same component styling as light', () {
    final light = AppTheme.lightTheme;
    final dark = AppTheme.darkTheme;

    expect(light.brightness, Brightness.light);
    expect(dark.brightness, Brightness.dark);

    expect(dark.navigationBarTheme.height, light.navigationBarTheme.height);
    expect(dark.snackBarTheme.behavior, SnackBarBehavior.floating);
    expect(dark.chipTheme.shape, light.chipTheme.shape);
    expect(
      dark.listTileTheme.contentPadding,
      light.listTileTheme.contentPadding,
    );
    expect(dark.outlinedButtonTheme.style, isNotNull);
    expect(dark.textButtonTheme.style, isNotNull);
    expect(dark.dividerTheme.thickness, light.dividerTheme.thickness);
  });
}

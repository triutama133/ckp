/// Design System Constants
/// Material Design 3 compliant spacing, typography, and layout constants

class AppSpacing {
  // Spacing scale (Material Design 3)
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
  static const double xxxl = 64;

  // Specific use cases
  static const double paddingSmall = sm;
  static const double paddingMedium = md;
  static const double paddingLarge = lg;
  static const double gapSmall = sm;
  static const double gapMedium = md;
  static const double gapLarge = lg;
}

class AppBorderRadius {
  // Border radius scale (Material Design 3)
  static const double none = 0;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 28;
  static const double full = 9999; // Pill shape

  // Specific components
  static const double button = full; // MD3 uses pill shape
  static const double card = md;
  static const double dialog = xxl;
  static const double bottomSheet = xxl;
  static const double textField = md;
}

class AppElevation {
  // Elevation levels (Material Design 3)
  static const double level0 = 0;
  static const double level1 = 1;
  static const double level2 = 3;
  static const double level3 = 6;
  static const double level4 = 8;
  static const double level5 = 12;
}

class AppIconSize {
  static const double xs = 16;
  static const double sm = 20;
  static const double md = 24;
  static const double lg = 32;
  static const double xl = 48;
  static const double xxl = 64;
}

class AppDuration {
  // Animation durations
  static const Duration instant = Duration(milliseconds: 0);
  static const Duration fast = Duration(milliseconds: 100);
  static const Duration normal = Duration(milliseconds: 200);
  static const Duration medium = Duration(milliseconds: 300);
  static const Duration slow = Duration(milliseconds: 500);
}

/// Custom semantic colors for financial app
class FinanceColors {
  // Transaction types
  static const int incomeColor = 0xFF4CAF50; // Green
  static const int expenseColor = 0xFFE53935; // Red
  static const int savingColor = 0xFF2196F3; // Blue
  static const int investmentColor = 0xFFFF9800; // Orange

  // Status colors
  static const int successColor = 0xFF4CAF50;
  static const int warningColor = 0xFFFF9800;
  static const int dangerColor = 0xFFE53935;
  static const int infoColor = 0xFF2196F3;

  // Chart colors (Material Design palette)
  static const List<int> chartColors = [
    0xFF6750A4, // Primary Purple
    0xFF2196F3, // Blue
    0xFF4CAF50, // Green
    0xFFFF9800, // Orange
    0xFFE53935, // Red
    0xFF9C27B0, // Purple
    0xFF00BCD4, // Cyan
    0xFFFFEB3B, // Yellow
  ];
}

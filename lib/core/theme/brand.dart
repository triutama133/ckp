import 'package:flutter/material.dart';

/// CoinVlo's colours, taken from the app icon: a deep emerald that fades to
/// ocean blue, with one small gold accent. Everything else in the app derives
/// from these so the icon, the screens and the tiles look like one product.
abstract final class CoinVloBrand {
  static const Color emerald = Color(0xFF0B673E);
  static const Color teal = Color(0xFF066061);
  static const Color ocean = Color(0xFF015A83);
  static const Color gold = Color(0xFFF6BD32);

  /// The colour the whole Material scheme grows from (between emerald and teal).
  static const Color seed = Color(0xFF0A6559);

  /// The icon's own gradient, for splash/login headers.
  static const LinearGradient gradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [emerald, teal, ocean],
  );

  // Tile colours: same depth and softness so a row of tiles looks like a
  // family, and dark enough for a white icon to read clearly.
  static const Color tileEmerald = Color(0xFF0B7A4B);
  static const Color tileOcean = Color(0xFF0A6C9B);
  static const Color tileTeal = Color(0xFF0A7C80);
  static const Color tileGreen = Color(0xFF2F8F6B);
  static const Color tileIndigo = Color(0xFF3E5C9A);
  static const Color tileViolet = Color(0xFF6A56B5);
  static const Color tileBerry = Color(0xFFB5476B);
  static const Color tileCoral = Color(0xFFD0503F);
  static const Color tileAmber = Color(0xFFD9822B);
  static const Color tileGold = Color(0xFFC8920E);
  static const Color tileSlate = Color(0xFF5B6B78);
}

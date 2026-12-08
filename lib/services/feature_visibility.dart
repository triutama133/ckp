import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:catatan_keuangan_pintar/services/menu_catalog.dart';

/// The features a new person does not need on day one. Switching one off only
/// hides it (tile, menu entry, Beranda section); the data stays untouched.
const optionalFeatureIds = <String>[
  'goals',
  'budgets',
  'recurring',
  'gold',
  'categories',
];

/// Beranda tiles for a brand-new install. Chat and manual entry are left out
/// on purpose: the bottom bar and the round "+" already lead there.
const simpleFavoriteIds = <String>['history', 'accounts', 'settings'];

/// Which optional features are switched on.
///
/// A phone that already has data keeps every feature on (nothing changes for
/// it). A fresh install starts small and the person adds features from
/// Menu → "Atur fitur".
class FeatureVisibility {
  FeatureVisibility._();
  static final FeatureVisibility instance = FeatureVisibility._();

  static const _prefKey = 'features_enabled';

  /// Until [load] runs everything is on, which is the safe default.
  final ValueNotifier<Set<String>> enabled = ValueNotifier(
    Set.of(optionalFeatureIds),
  );

  /// True for ids that are not optional, or optional and switched on.
  bool isOn(String id) =>
      !optionalFeatureIds.contains(id) || enabled.value.contains(id);

  /// How many of the optional features are on.
  int get enabledCount => optionalFeatureIds.where(isOn).length;

  /// Loads the saved choice. With nothing saved yet, an install that already
  /// has its database is treated as existing (all on); a fresh one starts
  /// simple. Call this before the database is first opened.
  Future<void> load({Future<bool> Function()? isExistingInstall}) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefKey);
    if (saved != null) {
      enabled.value = saved.where(optionalFeatureIds.contains).toSet();
      return;
    }
    final existing = await (isExistingInstall ?? _databaseFileExists)();
    if (existing) {
      enabled.value = Set.of(optionalFeatureIds);
    } else {
      enabled.value = <String>{};
      // Start the tiles small too, unless the person already picked some.
      if (!prefs.containsKey('menu_favorites')) {
        await prefs.setStringList('menu_favorites', simpleFavoriteIds);
      }
    }
    await prefs.setStringList(_prefKey, enabled.value.toList());
  }

  /// Switches one feature on or off and remembers it. Switching on also puts
  /// its tile on Beranda when there is room.
  Future<void> setFeature(String id, bool on) async {
    if (!optionalFeatureIds.contains(id)) return;
    final next = Set.of(enabled.value);
    on ? next.add(id) : next.remove(id);
    enabled.value = next;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefKey, next.toList());
    if (on) {
      final favs = MenuFavorites.instance.ids.value;
      if (!favs.contains(id) && favs.length < maxFavorites) {
        await MenuFavorites.instance.save([...favs, id]);
      }
    }
  }

  /// Turns every optional feature on, for example after restoring a backup so
  /// restored budgets, bills and goals are not hidden.
  Future<void> enableAll() async {
    enabled.value = Set.of(optionalFeatureIds);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefKey, optionalFeatureIds);
  }

  /// Test helper: forget everything and go back to "all on".
  @visibleForTesting
  void resetForTest() => enabled.value = Set.of(optionalFeatureIds);

  static Future<bool> _databaseFileExists() async {
    try {
      final dir = await getApplicationDocumentsDirectory();
      return File(p.join(dir.path, 'catatan_keuangan.db')).exists();
    } catch (_) {
      // If we cannot tell, keep everything visible.
      return true;
    }
  }
}

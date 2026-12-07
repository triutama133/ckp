import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The one answer to "where am I recording right now": Pribadi (null) or a
/// group id. Dashboard, chat, manual entry and gold all follow it, so a switch
/// on one tab is seen by the others at once instead of at the next restart.
class ActiveSpace {
  ActiveSpace._();
  static final ActiveSpace instance = ActiveSpace._();

  static const prefKey = 'selectedGroupId';

  /// null = Pribadi.
  final ValueNotifier<String?> groupId = ValueNotifier<String?>(null);

  /// Reads the saved choice. Call once at startup.
  Future<void> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(prefKey);
      groupId.value = (saved == null || saved.isEmpty) ? null : saved;
    } catch (_) {
      // Keep the in-memory value; the next select() will try to save again.
    }
  }

  /// Switches the space and remembers it. Listeners run before the write.
  Future<void> select(String? id) async {
    final next = (id == null || id.isEmpty) ? null : id;
    groupId.value = next;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (next == null) {
        await prefs.remove(prefKey);
      } else {
        await prefs.setString(prefKey, next);
      }
    } catch (_) {}
  }
}

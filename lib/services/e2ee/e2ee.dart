import 'package:catatan_keuangan_pintar/core/logging/app_logger.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_storage.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/row_sealer.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/supabase_e2ee_cloud.dart';
import 'package:flutter/foundation.dart';

/// App-wide entry point for Group encryption. The sync code calls these few
/// functions; everything else lives in [E2eeService].
class E2ee {
  E2ee._();

  static E2eeService? _service;
  static String? _forUser;

  /// Bumped whenever encryption state may have changed, so screens refresh.
  static final ValueNotifier<int> changes = ValueNotifier(0);

  static const _redownloadKey = 'e2ee.redownload';

  /// The service for the signed-in account, or null for a guest / signed-out.
  static E2eeService? get service {
    if (_service != null && _testing) return _service;
    if (!AuthService.instance.isLoggedIn) return null;
    final uid = AuthService.instance.userId;
    if (_service == null || _forUser != uid) {
      _service = E2eeService(
        userId: uid,
        store: ScopedE2eeKeyStore(SecureE2eeKeyStore(), uid),
        cloud: SupabaseE2eeCloud(),
      );
      _forUser = uid;
    }
    return _service;
  }

  static bool _testing = false;

  @visibleForTesting
  static void useForTest(E2eeService? s) {
    _service = s;
    _testing = s != null;
  }

  /// For each Group: learn whether it is encrypted, collect the keys others
  /// shared with me, and hand the key to members who still need it. Never throws.
  static Future<void> syncGroups(Iterable<String> groupIds) async {
    final s = service;
    if (s == null) return;
    try {
      await s.ensureIdentity();
    } catch (e) {
      AppLogger.warn('E2EE: could not publish my key yet: $e');
      return;
    }
    for (final g in groupIds) {
      try {
        await s.refreshGroup(g);
        if (!await s.isEncrypted(g)) continue;
        if (await s.fetchMyKeys(g)) {
          // A key just arrived: read what could not be opened before, and send
          // what this phone had to hold back. (After this sync pass.)
          await _markRedownload(g);
          _keyArrived.add(g);
        }
        await s.shareMissingKeys(g);
        if (await _iOwn(g)) await s.rotateIfMembersLeft(g);
      } catch (e) {
        AppLogger.warn('E2EE: sync failed for group $g: $e');
      }
    }
    changes.value++;
  }

  /// Only the Group's creator rotates automatically, so two people never make
  /// two different "next" keys at once.
  static Future<bool> _iOwn(String groupId) async {
    try {
      final groups = await DBService.instance.getGroups();
      return groups.any(
        (g) => g.id == groupId && g.createdBy == AuthService.instance.userId,
      );
    } catch (_) {
      return false;
    }
  }

  static final Set<String> _keyArrived = {};

  /// Groups whose key arrived during the last [syncGroups]; the caller sends
  /// held-back data for them and clears the set.
  static Set<String> takeKeyArrived() {
    final out = {..._keyArrived};
    _keyArrived.clear();
    return out;
  }

  /// Whether this phone knows [groupId] to be encrypted.
  static Future<bool> isGroupEncrypted(String groupId) async {
    final s = service;
    if (s == null) return false;
    try {
      return await s.isEncrypted(groupId);
    } catch (_) {
      return false;
    }
  }

  /// Seals rows for upload. Rows of an encrypted Group whose key this phone does
  /// not have yet are left out (never sent readable); they go up after the key
  /// arrives. Returns the rows that may be uploaded.
  static Future<List<Map<String, dynamic>>> sealRows(
    String table,
    List<Map<String, dynamic>> rows,
  ) async {
    final s = service;
    if (s == null || !RowSealer.handles(table)) return rows;
    final out = <Map<String, dynamic>>[];
    for (final row in rows) {
      try {
        out.add(await s.sealRow(table, row));
      } on GroupKeyUnavailable catch (e) {
        AppLogger.warn(
          'E2EE: holding back $table ${row['id']} until the key for ${e.groupId} arrives',
        );
      }
    }
    return out;
  }

  /// Seals one row; throws [GroupKeyUnavailable] if it cannot be sent safely.
  static Future<Map<String, dynamic>> sealRow(
    String table,
    Map<String, dynamic> row,
  ) async {
    final s = service;
    if (s == null || !RowSealer.handles(table)) return row;
    return s.sealRow(table, row);
  }

  /// Opens a downloaded row. Returns null when the key is not here yet (the
  /// Group is then flagged for a full re-download once it is).
  static Future<Map<String, dynamic>?> openRow(
    String table,
    Map<String, dynamic> row,
  ) async {
    if (!RowSealer.isSealed(row)) return row;
    final s = service;
    final groupId = row['group_id'] as String?;
    if (s == null) return null;
    try {
      return await s.openRow(table, row);
    } on GroupKeyUnavailable {
      if (groupId != null) await _markRedownload(groupId);
      return null;
    } catch (e) {
      AppLogger.warn('E2EE: could not open $table ${row['id']}: $e');
      return null;
    }
  }

  static Future<void> _markRedownload(String groupId) async {
    final s = service;
    if (s == null) return;
    final raw = await s.store.read(_redownloadKey);
    final set = {...?raw?.split(',').where((x) => x.isNotEmpty), groupId};
    await s.store.write(_redownloadKey, set.join(','));
  }

  /// Groups whose rows must be downloaded again from the start (some could not
  /// be opened before). Clears the list.
  static Future<Set<String>> takeRedownloadGroups() async {
    final s = service;
    if (s == null) return {};
    final raw = await s.store.read(_redownloadKey);
    if (raw == null || raw.isEmpty) return {};
    await s.store.delete(_redownloadKey);
    return raw.split(',').where((x) => x.isNotEmpty).toSet();
  }

  /// Forget this account's keys on this phone. Only for deleting the account:
  /// signing out keeps them, so signing back in needs no new key from anyone.
  static Future<void> wipe() async {
    try {
      await _service?.wipe();
    } catch (_) {}
    if (!_testing) _service = null;
    _forUser = null;
    changes.value++;
  }
}

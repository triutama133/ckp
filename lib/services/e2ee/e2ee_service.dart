import 'dart:convert';
import 'dart:typed_data';

import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_cloud.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_storage.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/group_cipher.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/row_sealer.dart';

/// Where a Group stands on this phone.
enum GroupEncryptionState {
  /// Not encrypted: rows are stored readable, as before.
  off,

  /// Encrypted and this phone holds the key.
  ready,

  /// Encrypted, but this phone has no key yet. It must not upload anything
  /// from this Group until another member shares the key.
  waitingForKey,
}

/// Thrown instead of uploading readable data for an encrypted Group.
class GroupKeyUnavailable implements Exception {
  final String groupId;
  const GroupKeyUnavailable(this.groupId);
  @override
  String toString() => 'GroupKeyUnavailable($groupId)';
}

/// A member's public key changed since we first saw it (new phone, reinstall,
/// or something worse). Shown to the group so people can check.
class KeyChange {
  final String userId;
  final String oldFingerprint;
  final String newFingerprint;
  const KeyChange(this.userId, this.oldFingerprint, this.newFingerprint);
}

/// Group end-to-end encryption for this phone: identity key, group keys,
/// sharing keys with members, and sealing/opening rows.
class E2eeService {
  final String userId;
  final E2eeKeyStore store;
  final E2eeCloud cloud;

  E2eeService({required this.userId, required this.store, required this.cloud});

  static const _privKey = 'e2ee.identity.private';
  static const _groupsKey = 'e2ee.groups';

  Uint8List? _priv;
  Uint8List? _pub;
  final Map<String, Uint8List> _keyCache = {};
  final List<KeyChange> keyChanges = [];

  // ---------------- identity ----------------

  /// Creates this phone's identity on first use and publishes the public half.
  Future<void> ensureIdentity() async {
    if (_priv == null) {
      final stored = await store.read(_privKey);
      if (stored != null) {
        _priv = base64Decode(stored);
        _pub = await GroupCipher.publicFromPrivate(_priv!);
      } else {
        final pair = await GroupCipher.newIdentity();
        _priv = pair.$1;
        _pub = pair.$2;
        await store.write(_privKey, base64Encode(_priv!));
      }
    }
    await cloud.publishPublicKey(userId, base64Encode(_pub!));
  }

  Future<Uint8List> get publicKey async {
    await _loadIdentity();
    return _pub!;
  }

  /// Fingerprint of my own public key, to read out to a family member.
  Future<String> get myFingerprint async =>
      GroupCipher.fingerprint(await publicKey);

  Future<void> _loadIdentity() async {
    if (_priv != null) return;
    final stored = await store.read(_privKey);
    if (stored == null) {
      await ensureIdentity();
      return;
    }
    _priv = base64Decode(stored);
    _pub = await GroupCipher.publicFromPrivate(_priv!);
  }

  // ---------------- what we know about groups ----------------

  Future<Map<String, int>> _knownGroups() async {
    final raw = await store.read(_groupsKey);
    if (raw == null) return {};
    return (jsonDecode(raw) as Map<String, dynamic>).map(
      (k, v) => MapEntry(k, (v as num).toInt()),
    );
  }

  Future<void> _rememberGroup(String groupId, int version) async {
    final m = await _knownGroups();
    m[groupId] = version;
    await store.write(_groupsKey, jsonEncode(m));
  }

  /// Asks the cloud whether [groupId] is encrypted and remembers the answer.
  Future<void> refreshGroup(String groupId) async {
    final info = await cloud.groupInfo(groupId);
    // Encryption is one-way on the server, so a phone never goes back to
    // "not encrypted". A Group whose row is no longer visible (the person was
    // removed) also reads as "not encrypted"; believing that would make this
    // phone try to send readable rows for it.
    if (!info.encrypted) return;
    final m = await _knownGroups();
    m[groupId] = info.keyVersion;
    await store.write(_groupsKey, jsonEncode(m));
  }

  Future<bool> isEncrypted(String groupId) async =>
      (await _knownGroups()).containsKey(groupId);

  Future<int?> currentVersion(String groupId) async =>
      (await _knownGroups())[groupId];

  Future<GroupEncryptionState> stateOf(String groupId) async {
    final v = await currentVersion(groupId);
    if (v == null) return GroupEncryptionState.off;
    return await _groupKey(groupId, v) == null
        ? GroupEncryptionState.waitingForKey
        : GroupEncryptionState.ready;
  }

  // ---------------- group keys ----------------

  String _keyName(String groupId, int v) => 'e2ee.gk.$groupId.$v';

  Future<Uint8List?> _groupKey(String groupId, int version) async {
    final name = _keyName(groupId, version);
    final cached = _keyCache[name];
    if (cached != null) return cached;
    final stored = await store.read(name);
    if (stored == null) return null;
    return _keyCache[name] = base64Decode(stored);
  }

  Future<void> _saveGroupKey(String groupId, int version, Uint8List key) async {
    _keyCache[_keyName(groupId, version)] = key;
    await store.write(_keyName(groupId, version), base64Encode(key));
  }

  /// Turns encryption on for [groupId] (the owner does this). Creates the key,
  /// shares it with every member who already has a public key, and tells the
  /// cloud. Members without one yet are served by [shareMissingKeys] later.
  Future<void> enableEncryption(String groupId) async {
    await ensureIdentity();
    const version = 1;
    final key = await GroupCipher.newGroupKey();
    await _saveGroupKey(groupId, version, key);
    final members = await cloud.acceptedMemberIds(groupId);
    await _shareWith(groupId, version, key, members);
    await _snapshotMembers(groupId, members);
    await cloud.setGroupEncryption(
      groupId,
      encrypted: true,
      keyVersion: version,
    );
    await _rememberGroup(groupId, version);
  }

  /// Makes a new key after a member left or was removed, and shares it with the
  /// people who remain. Old rows stay readable with the old key; new rows use
  /// the new one, which the removed person never receives.
  Future<void> rotateKey(String groupId) async {
    await ensureIdentity();
    final current = await currentVersion(groupId);
    if (current == null) return;
    final version = current + 1;
    final key = await GroupCipher.newGroupKey();
    await _saveGroupKey(groupId, version, key);
    final members = await cloud.acceptedMemberIds(groupId);
    await _shareWith(groupId, version, key, members);
    await _snapshotMembers(groupId, members);
    await cloud.setGroupEncryption(
      groupId,
      encrypted: true,
      keyVersion: version,
    );
    await _rememberGroup(groupId, version);
  }

  Future<int> _shareWith(
    String groupId,
    int version,
    Uint8List key,
    List<String> members,
  ) async {
    if (members.isEmpty) return 0;
    final pubs = await cloud.publicKeys(members);
    final envelopes = <KeyEnvelope>[];
    for (final m in members) {
      final pub = pubs[m];
      if (pub == null) continue; // they have not opened the app on this version
      if (m != userId) await _notePublicKey(m, pub);
      envelopes.add(
        KeyEnvelope(
          groupId: groupId,
          userId: m,
          keyVersion: version,
          wrappedKey: await GroupCipher.wrapGroupKey(
            groupKey: key,
            groupId: groupId,
            keyVersion: version,
            senderPrivate: _priv!,
            senderPublic: _pub!,
            recipientPublic: base64Decode(pub),
          ),
          senderUserId: userId,
          senderPublicKey: base64Encode(_pub!),
          recipientPublicKey: pub,
        ),
      );
    }
    if (envelopes.isNotEmpty) await cloud.putEnvelopes(envelopes);
    return envelopes.length;
  }

  /// If I hold the current key, hands it to every accepted member who does not
  /// have an envelope yet (a new member, or someone on a new phone). Returns
  /// how many people were served.
  Future<int> shareMissingKeys(String groupId) async {
    await ensureIdentity();
    final current = await currentVersion(groupId);
    if (current == null) return 0;
    final members = await cloud.acceptedMemberIds(groupId);
    if (members.isEmpty) return 0;
    final pubs = await cloud.publicKeys(members);
    // A member who left must be noticed before the snapshot moves on.
    final raw = await store.read(_membersName(groupId));
    final before = (raw ?? '').split(',').where((x) => x.isNotEmpty).toSet();
    final someoneLeft = before.difference(members.toSet()).isNotEmpty;
    final haveByMember = {
      for (final m in members) m: await cloud.envelopesFor(m, groupId),
    };
    var served = 0;
    // Every version I hold, so a new phone can also read older rows.
    for (var version = 1; version <= current; version++) {
      final key = await _groupKey(groupId, version);
      if (key == null) continue;
      final missing = <String>[];
      for (final m in members) {
        final pub = pubs[m];
        if (pub == null) continue; // nothing to wrap for yet
        // Missing, or made for a key they no longer use (new phone / reinstall).
        final ok = haveByMember[m]!.any(
          (e) => e.keyVersion == version && e.recipientPublicKey == pub,
        );
        if (!ok) missing.add(m);
      }
      if (missing.isNotEmpty) {
        served += await _shareWith(groupId, version, key, missing);
      }
    }
    // Do not record the smaller member list while a removal is still waiting
    // for the owner to rotate the key.
    if (!someoneLeft) await _snapshotMembers(groupId, members);
    return served;
  }

  Future<void> _notePublicKey(String member, String pub) async {
    final pinName = 'e2ee.pin.$member';
    final old = await store.read(pinName);
    if (old != null && old != pub) {
      keyChanges.add(
        KeyChange(
          member,
          await GroupCipher.fingerprint(base64Decode(old)),
          await GroupCipher.fingerprint(base64Decode(pub)),
        ),
      );
    }
    await store.write(pinName, pub);
  }

  String _membersName(String groupId) => 'e2ee.members.$groupId';

  Future<void> _snapshotMembers(String groupId, List<String> members) =>
      store.write(_membersName(groupId), members.join(','));

  /// If someone who had the key is no longer an accepted member (removed or
  /// left), makes a new key and shares it with the people who remain, so the
  /// leaver cannot read anything written from now on. Only the owner should
  /// call this on its own; returns true when it rotated.
  Future<bool> rotateIfMembersLeft(String groupId) async {
    final raw = await store.read(_membersName(groupId));
    if (raw == null) return false;
    final before = raw.split(',').where((x) => x.isNotEmpty).toSet();
    final now = (await cloud.acceptedMemberIds(groupId)).toSet();
    if (before.difference(now).isEmpty) return false;
    await rotateKey(groupId);
    return true;
  }

  /// Pulls the keys other members have shared with me and stores them.
  /// Returns true when a new key arrived.
  Future<bool> fetchMyKeys(String groupId) async {
    await ensureIdentity();
    final envelopes = await cloud.envelopesFor(userId, groupId);
    if (envelopes.isEmpty) return false;
    final members = (await cloud.acceptedMemberIds(groupId)).toSet();
    var gotNew = false;
    for (final e in envelopes) {
      if (await _groupKey(groupId, e.keyVersion) != null) continue;
      // Only accept keys from someone who is in the Group.
      if (!members.contains(e.senderUserId)) continue;
      try {
        final key = await GroupCipher.unwrapGroupKey(
          wrapped: e.wrappedKey,
          groupId: groupId,
          keyVersion: e.keyVersion,
          myPrivate: _priv!,
          myPublic: _pub!,
          senderPublic: base64Decode(e.senderPublicKey),
        );
        await _saveGroupKey(groupId, e.keyVersion, key);
        gotNew = true;
      } on GroupCryptoException {
        // Not for this phone's identity (for example an older install).
      }
    }
    return gotNew;
  }

  // ---------------- rows ----------------

  /// Prepares [row] for upload. Readable Groups pass through; encrypted ones are
  /// sealed. Never returns readable data for an encrypted Group: it throws
  /// [GroupKeyUnavailable] instead.
  Future<Map<String, dynamic>> sealRow(
    String table,
    Map<String, dynamic> row,
  ) async {
    final groupId = row['group_id'] as String?;
    if (groupId == null || groupId.isEmpty || !RowSealer.handles(table)) {
      return row;
    }
    final version = await currentVersion(groupId);
    if (version == null) return row;
    final key = await _groupKey(groupId, version);
    if (key == null) throw GroupKeyUnavailable(groupId);
    return RowSealer.seal(
      table: table,
      row: row,
      groupKey: key,
      keyVersion: version,
    );
  }

  /// Opens a downloaded row. Readable rows pass through. Throws
  /// [GroupKeyUnavailable] when the key for that row has not arrived yet.
  Future<Map<String, dynamic>> openRow(
    String table,
    Map<String, dynamic> row,
  ) async {
    if (!RowSealer.isSealed(row)) return row;
    final groupId = row['group_id'] as String?;
    if (groupId == null) throw const GroupKeyUnavailable('');
    final version = (row['key_version'] as num?)?.toInt() ?? 1;
    var key = await _groupKey(groupId, version);
    if (key == null) {
      await fetchMyKeys(groupId);
      key = await _groupKey(groupId, version);
    }
    if (key == null) throw GroupKeyUnavailable(groupId);
    return RowSealer.open(table: table, row: row, groupKey: key);
  }

  /// Forget everything on this phone (sign-out of the account).
  Future<void> wipe() async {
    for (final k in await store.keys()) {
      if (k.startsWith('e2ee.')) await store.delete(k);
    }
    _keyCache.clear();
    _priv = null;
    _pub = null;
  }
}

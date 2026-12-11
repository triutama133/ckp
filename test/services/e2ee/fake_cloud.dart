import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_cloud.dart';

/// An in-memory server shared by several "phones" in a test.
class FakeE2eeCloud implements E2eeCloud {
  final Map<String, String> pubs = {};
  final List<KeyEnvelope> envelopes = [];
  final Map<String, List<String>> members = {};
  final Map<String, GroupEncryptionInfo> info = {};

  @override
  Future<void> publishPublicKey(String userId, String key) async =>
      pubs[userId] = key;

  @override
  Future<Map<String, String>> publicKeys(List<String> userIds) async => {
    for (final u in userIds)
      if (pubs.containsKey(u)) u: pubs[u]!,
  };

  @override
  Future<void> putEnvelopes(List<KeyEnvelope> list) async {
    for (final e in list) {
      envelopes.removeWhere(
        (x) =>
            x.groupId == e.groupId &&
            x.userId == e.userId &&
            x.keyVersion == e.keyVersion,
      );
      envelopes.add(e);
    }
  }

  @override
  Future<List<KeyEnvelope>> envelopesFor(String userId, String groupId) async =>
      [
        for (final e in envelopes)
          if (e.userId == userId && e.groupId == groupId) e,
      ];

  @override
  Future<List<String>> acceptedMemberIds(String groupId) async =>
      List.of(members[groupId] ?? const []);

  @override
  Future<GroupEncryptionInfo> groupInfo(String groupId) async =>
      info[groupId] ??
      const GroupEncryptionInfo(encrypted: false, keyVersion: 0);

  @override
  Future<void> setGroupEncryption(
    String groupId, {
    required bool encrypted,
    required int keyVersion,
  }) async => info[groupId] = GroupEncryptionInfo(
    encrypted: encrypted,
    keyVersion: keyVersion,
  );
}

/// A group key wrapped for one member.
class KeyEnvelope {
  final String groupId;
  final String userId; // who it is for
  final int keyVersion;
  final String wrappedKey;
  final String senderUserId;
  final String senderPublicKey; // base64
  final String recipientPublicKey; // base64: which key it was wrapped for

  const KeyEnvelope({
    required this.groupId,
    required this.userId,
    required this.keyVersion,
    required this.wrappedKey,
    required this.senderUserId,
    required this.senderPublicKey,
    required this.recipientPublicKey,
  });
}

/// What the cloud says about a Group's encryption.
class GroupEncryptionInfo {
  final bool encrypted;
  final int keyVersion;
  const GroupEncryptionInfo({
    required this.encrypted,
    required this.keyVersion,
  });
}

/// The few server operations E2EE needs. Supabase implements it for real; tests
/// use an in-memory fake so a whole multi-phone story can run offline.
abstract class E2eeCloud {
  Future<void> publishPublicKey(String userId, String publicKeyBase64);

  /// userId → public key (base64) for those who have published one.
  Future<Map<String, String>> publicKeys(List<String> userIds);

  Future<void> putEnvelopes(List<KeyEnvelope> envelopes);

  Future<List<KeyEnvelope>> envelopesFor(String userId, String groupId);

  Future<List<String>> acceptedMemberIds(String groupId);

  Future<GroupEncryptionInfo> groupInfo(String groupId);

  Future<void> setGroupEncryption(
    String groupId, {
    required bool encrypted,
    required int keyVersion,
  });
}

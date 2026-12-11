import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Low-level cryptography for Group end-to-end encryption. No storage, no
/// network: just keys, wrapping and sealing, so it can be tested on its own.
///
/// * Content is sealed with AES-256-GCM using a random 256-bit **group key**.
/// * Each person has a long-term X25519 **identity key pair**. The group key is
///   handed to a member by "wrapping" it: X25519 agreement between the sender's
///   private key and the member's public key, HKDF-SHA256, then AES-256-GCM.
class GroupCipher {
  GroupCipher._();

  static final AesGcm _aes = AesGcm.with256bits();
  static final X25519 _x25519 = X25519();
  static final Hkdf _hkdf = Hkdf(hmac: Hmac.sha256(), outputLength: 32);

  static const _sealPrefix = 'v1.';
  static const _nonceLength = 12;
  static const _macLength = 16;

  // ---- identity keys ----

  /// A new identity key pair: (private, public), 32 bytes each.
  static Future<(Uint8List, Uint8List)> newIdentity() async {
    final pair = await _x25519.newKeyPair();
    final data = await pair.extract();
    final priv = await pair.extractPrivateKeyBytes();
    return (Uint8List.fromList(priv), Uint8List.fromList(data.publicKey.bytes));
  }

  /// The public key that goes with [privateKey].
  static Future<Uint8List> publicFromPrivate(Uint8List privateKey) async {
    final pair = await _x25519.newKeyPairFromSeed(privateKey);
    final data = await pair.extract();
    return Uint8List.fromList(data.publicKey.bytes);
  }

  /// A short, readable fingerprint of a public key, for comparing in person
  /// ("do we both see 1A2B 3C4D …?"). Catches a server that swaps keys.
  static Future<String> fingerprint(Uint8List publicKey) async {
    final hash = await Sha256().hash(publicKey);
    final hex = hash.bytes
        .take(10)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join()
        .toUpperCase();
    return [
      for (var i = 0; i < hex.length; i += 4) hex.substring(i, i + 4),
    ].join(' ');
  }

  // ---- group keys ----

  static Future<Uint8List> newGroupKey() async {
    final key = await _aes.newSecretKey();
    return Uint8List.fromList(await key.extractBytes());
  }

  static Future<SecretKey> _wrapKey({
    required Uint8List myPrivate,
    required Uint8List theirPublic,
    required String groupId,
    required int keyVersion,
  }) async {
    final me = await _x25519.newKeyPairFromSeed(myPrivate);
    final shared = await _x25519.sharedSecretKey(
      keyPair: me,
      remotePublicKey: SimplePublicKey(theirPublic, type: KeyPairType.x25519),
    );
    return _hkdf.deriveKey(
      secretKey: shared,
      info: utf8.encode('ckp-e2ee-wrap-v1|$groupId|$keyVersion'),
    );
  }

  static List<int> _wrapAad(
    String groupId,
    int keyVersion,
    Uint8List senderPublic,
    Uint8List recipientPublic,
  ) => [
    ...utf8.encode('$groupId|$keyVersion|'),
    ...senderPublic,
    ...recipientPublic,
  ];

  /// Wraps [groupKey] so only the holder of [recipientPublic]'s private key can
  /// open it. The result is safe to store on the server.
  static Future<String> wrapGroupKey({
    required Uint8List groupKey,
    required String groupId,
    required int keyVersion,
    required Uint8List senderPrivate,
    required Uint8List senderPublic,
    required Uint8List recipientPublic,
  }) async {
    final wrap = await _wrapKey(
      myPrivate: senderPrivate,
      theirPublic: recipientPublic,
      groupId: groupId,
      keyVersion: keyVersion,
    );
    final box = await _aes.encrypt(
      groupKey,
      secretKey: wrap,
      aad: _wrapAad(groupId, keyVersion, senderPublic, recipientPublic),
    );
    return _pack(box);
  }

  /// Opens a wrapped group key. Throws [GroupCryptoException] when it was not
  /// wrapped for this person, was tampered with, or belongs to another group.
  static Future<Uint8List> unwrapGroupKey({
    required String wrapped,
    required String groupId,
    required int keyVersion,
    required Uint8List myPrivate,
    required Uint8List myPublic,
    required Uint8List senderPublic,
  }) async {
    try {
      final wrap = await _wrapKey(
        myPrivate: myPrivate,
        theirPublic: senderPublic,
        groupId: groupId,
        keyVersion: keyVersion,
      );
      final plain = await _aes.decrypt(
        _unpack(wrapped),
        secretKey: wrap,
        aad: _wrapAad(groupId, keyVersion, senderPublic, myPublic),
      );
      return Uint8List.fromList(plain);
    } catch (_) {
      throw const GroupCryptoException('Could not open the group key');
    }
  }

  // ---- sealing content ----

  /// Encrypts [plain] with [groupKey]. [aad] ties the ciphertext to where it
  /// belongs (table, row id, group, key version): moving it elsewhere fails.
  static Future<String> seal({
    required Uint8List groupKey,
    required List<int> plain,
    required String aad,
  }) async {
    final box = await _aes.encrypt(
      plain,
      secretKey: SecretKey(groupKey),
      aad: utf8.encode(aad),
    );
    return _pack(box);
  }

  static Future<List<int>> open({
    required Uint8List groupKey,
    required String sealed,
    required String aad,
  }) async {
    try {
      return await _aes.decrypt(
        _unpack(sealed),
        secretKey: SecretKey(groupKey),
        aad: utf8.encode(aad),
      );
    } catch (_) {
      throw const GroupCryptoException('Could not decrypt');
    }
  }

  static bool looksSealed(Object? value) =>
      value is String && value.startsWith(_sealPrefix);

  static String _pack(SecretBox box) {
    final bytes = BytesBuilder()
      ..add(box.nonce)
      ..add(box.cipherText)
      ..add(box.mac.bytes);
    return '$_sealPrefix${base64Encode(bytes.toBytes())}';
  }

  static SecretBox _unpack(String packed) {
    if (!packed.startsWith(_sealPrefix)) {
      throw const GroupCryptoException('Unknown format');
    }
    final bytes = base64Decode(packed.substring(_sealPrefix.length));
    if (bytes.length < _nonceLength + _macLength) {
      throw const GroupCryptoException('Too short');
    }
    return SecretBox(
      bytes.sublist(_nonceLength, bytes.length - _macLength),
      nonce: bytes.sublist(0, _nonceLength),
      mac: Mac(bytes.sublist(bytes.length - _macLength)),
    );
  }
}

class GroupCryptoException implements Exception {
  final String message;
  const GroupCryptoException(this.message);
  @override
  String toString() => 'GroupCryptoException: $message';
}

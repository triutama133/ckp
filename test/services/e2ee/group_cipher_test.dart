import 'dart:convert';
import 'dart:typed_data';

import 'package:catatan_keuangan_pintar/services/e2ee/group_cipher.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('seal then open returns the same bytes', () async {
    final key = await GroupCipher.newGroupKey();
    final sealed = await GroupCipher.seal(
      groupKey: key,
      plain: utf8.encode('gaji 10 juta'),
      aad: 'transactions|t1|g1|1',
    );
    expect(GroupCipher.looksSealed(sealed), isTrue);
    expect(sealed, isNot(contains('gaji')));
    final back = await GroupCipher.open(
      groupKey: key,
      sealed: sealed,
      aad: 'transactions|t1|g1|1',
    );
    expect(utf8.decode(back), 'gaji 10 juta');
  });

  test('the same text seals differently each time (random nonce)', () async {
    final key = await GroupCipher.newGroupKey();
    Future<String> s() =>
        GroupCipher.seal(groupKey: key, plain: utf8.encode('x'), aad: 'a');
    expect(await s(), isNot(await s()));
  });

  test('a different key, aad or a flipped byte cannot open it', () async {
    final key = await GroupCipher.newGroupKey();
    final other = await GroupCipher.newGroupKey();
    final sealed = await GroupCipher.seal(
      groupKey: key,
      plain: utf8.encode('secret'),
      aad: 'row1',
    );
    expect(
      () => GroupCipher.open(groupKey: other, sealed: sealed, aad: 'row1'),
      throwsA(isA<GroupCryptoException>()),
    );
    expect(
      () => GroupCipher.open(groupKey: key, sealed: sealed, aad: 'row2'),
      throwsA(isA<GroupCryptoException>()),
    );
    final bytes = base64Decode(sealed.substring(3));
    bytes[bytes.length - 20] ^= 1;
    expect(
      () => GroupCipher.open(
        groupKey: key,
        sealed: 'v1.${base64Encode(bytes)}',
        aad: 'row1',
      ),
      throwsA(isA<GroupCryptoException>()),
    );
  });

  test('garbage and short input fail cleanly', () async {
    final key = await GroupCipher.newGroupKey();
    for (final bad in ['', 'hello', 'v1.', 'v1.AAAA']) {
      expect(
        () => GroupCipher.open(groupKey: key, sealed: bad, aad: 'a'),
        throwsA(isA<GroupCryptoException>()),
      );
    }
  });

  group('wrapping the group key for a member', () {
    late (Uint8List, Uint8List) alice, bob, eve;
    late Uint8List groupKey;

    setUp(() async {
      alice = await GroupCipher.newIdentity();
      bob = await GroupCipher.newIdentity();
      eve = await GroupCipher.newIdentity();
      groupKey = await GroupCipher.newGroupKey();
    });

    Future<String> aliceWrapsForBob({String group = 'g1', int v = 1}) =>
        GroupCipher.wrapGroupKey(
          groupKey: groupKey,
          groupId: group,
          keyVersion: v,
          senderPrivate: alice.$1,
          senderPublic: alice.$2,
          recipientPublic: bob.$2,
        );

    test('Bob can open what Alice wrapped for him', () async {
      final wrapped = await aliceWrapsForBob();
      final back = await GroupCipher.unwrapGroupKey(
        wrapped: wrapped,
        groupId: 'g1',
        keyVersion: 1,
        myPrivate: bob.$1,
        myPublic: bob.$2,
        senderPublic: alice.$2,
      );
      expect(back, groupKey);
    });

    test(
      'Eve cannot open it, and neither can Bob with the wrong context',
      () async {
        final wrapped = await aliceWrapsForBob();
        Future<Uint8List> tryOpen({
          required Uint8List priv,
          required Uint8List pub,
          String group = 'g1',
          int v = 1,
          Uint8List? sender,
        }) => GroupCipher.unwrapGroupKey(
          wrapped: wrapped,
          groupId: group,
          keyVersion: v,
          myPrivate: priv,
          myPublic: pub,
          senderPublic: sender ?? alice.$2,
        );
        expect(
          () => tryOpen(priv: eve.$1, pub: eve.$2),
          throwsA(isA<GroupCryptoException>()),
        );
        expect(
          () => tryOpen(priv: bob.$1, pub: bob.$2, group: 'g2'),
          throwsA(isA<GroupCryptoException>()),
        );
        expect(
          () => tryOpen(priv: bob.$1, pub: bob.$2, v: 2),
          throwsA(isA<GroupCryptoException>()),
        );
        expect(
          () => tryOpen(priv: bob.$1, pub: bob.$2, sender: eve.$2),
          throwsA(isA<GroupCryptoException>()),
        );
      },
    );
  });

  test(
    'the public key is derived from the private key; fingerprint is stable',
    () async {
      final id = await GroupCipher.newIdentity();
      expect(await GroupCipher.publicFromPrivate(id.$1), id.$2);
      final f1 = await GroupCipher.fingerprint(id.$2);
      expect(f1, await GroupCipher.fingerprint(id.$2));
      expect(f1, matches(RegExp(r'^([0-9A-F]{4} ){4}[0-9A-F]{4}$')));
      final other = await GroupCipher.newIdentity();
      expect(await GroupCipher.fingerprint(other.$2), isNot(f1));
    },
  );
}

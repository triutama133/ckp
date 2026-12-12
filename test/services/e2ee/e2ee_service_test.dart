import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_cloud.dart';

E2eeService phone(String user, FakeE2eeCloud cloud, [E2eeKeyStore? store]) =>
    E2eeService(
      userId: user,
      store: store ?? MemoryE2eeKeyStore(),
      cloud: cloud,
    );

Map<String, dynamic> txRow(String id, String group, {num amount = 50000}) => {
  'id': id,
  'group_id': group,
  'user_id': 'owner',
  'amount': amount,
  'description': 'belanja bulanan',
  'category': 'Groceries',
  'date': '2026-12-01T00:00:00.000Z',
  'created_at': '2026-12-01T00:00:00.000Z',
};

void main() {
  scopedStoreTests();
  rotationOnLeaveTests();
  late FakeE2eeCloud cloud;
  setUp(() {
    cloud = FakeE2eeCloud()..members['g1'] = ['owner', 'sari'];
  });

  test('a Group that is not encrypted passes rows through untouched', () async {
    final owner = phone('owner', cloud);
    await owner.ensureIdentity();
    final row = txRow('t1', 'g1');
    expect(await owner.sealRow('transactions', row), row);
    expect(await owner.stateOf('g1'), GroupEncryptionState.off);
    // personal rows (no group) never get sealed
    expect(await owner.sealRow('transactions', {'id': 'p', 'amount': 1}), {
      'id': 'p',
      'amount': 1,
    });
  });

  test(
    'owner encrypts; a member who already published a key can read',
    () async {
      final owner = phone('owner', cloud);
      final sari = phone('sari', cloud);
      await owner.ensureIdentity();
      await sari.ensureIdentity();

      await owner.enableEncryption('g1');
      expect(cloud.info['g1']!.encrypted, isTrue);
      expect(await owner.stateOf('g1'), GroupEncryptionState.ready);

      final sealed = await owner.sealRow('transactions', txRow('t1', 'g1'));
      expect(sealed['enc'], isNotNull);
      expect(sealed['amount'], 0);

      // Sari's phone learns the Group is encrypted, gets the key, reads the row.
      await sari.refreshGroup('g1');
      expect(await sari.stateOf('g1'), GroupEncryptionState.waitingForKey);
      expect(await sari.fetchMyKeys('g1'), isTrue);
      expect(await sari.stateOf('g1'), GroupEncryptionState.ready);
      final opened = await sari.openRow('transactions', sealed);
      expect(opened, txRow('t1', 'g1'));
    },
  );

  test(
    'a phone that can no longer see the Group still knows it is encrypted',
    () async {
      final owner = phone('owner', cloud);
      final sari = phone('sari', cloud);
      await owner.ensureIdentity();
      await sari.ensureIdentity();
      await owner.enableEncryption('g1');
      await sari.refreshGroup('g1');
      expect(await sari.isEncrypted('g1'), isTrue);

      // Sari is removed: the server now shows her no row for the Group, which
      // reads as "not encrypted".
      cloud.info.remove('g1');
      await sari.refreshGroup('g1');

      expect(await sari.isEncrypted('g1'), isTrue);
    },
  );

  test('a phone without the key refuses to upload readable data', () async {
    final owner = phone('owner', cloud);
    final sari = phone('sari', cloud);
    await owner.ensureIdentity();
    await owner.enableEncryption('g1'); // Sari has not published a key yet
    await sari.ensureIdentity();
    await sari.refreshGroup('g1');

    expect(
      () => sari.sealRow('transactions', txRow('t2', 'g1')),
      throwsA(isA<GroupKeyUnavailable>()),
    );
    // and cannot read what the owner wrote
    final sealed = await owner.sealRow('transactions', txRow('t1', 'g1'));
    expect(
      () => sari.openRow('transactions', sealed),
      throwsA(isA<GroupKeyUnavailable>()),
    );

    // The owner's phone later shares the key (Sari published hers meanwhile).
    expect(await owner.shareMissingKeys('g1'), 1);
    expect(await sari.fetchMyKeys('g1'), isTrue);
    expect((await sari.openRow('transactions', sealed))['amount'], 50000);
    expect(await owner.shareMissingKeys('g1'), 0); // nothing left to share
  });

  test(
    'a new member who joins later is served by any member who has the key',
    () async {
      final owner = phone('owner', cloud);
      final sari = phone('sari', cloud);
      await owner.ensureIdentity();
      await sari.ensureIdentity();
      await owner.enableEncryption('g1');
      await sari.refreshGroup('g1');
      await sari.fetchMyKeys('g1');

      cloud.members['g1']!.add('budi');
      final budi = phone('budi', cloud);
      await budi.ensureIdentity();
      await budi.refreshGroup('g1');
      expect(await budi.stateOf('g1'), GroupEncryptionState.waitingForKey);

      // Sari (not the owner) shares it.
      expect(await sari.shareMissingKeys('g1'), 1);
      await budi.fetchMyKeys('g1');
      final sealed = await owner.sealRow('transactions', txRow('t1', 'g1'));
      expect(
        (await budi.openRow('transactions', sealed))['description'],
        'belanja bulanan',
      );
    },
  );

  test(
    'reinstall: a new phone is re-served and can read old and new rows',
    () async {
      final owner = phone('owner', cloud);
      var sariStore = MemoryE2eeKeyStore();
      var sari = phone('sari', cloud, sariStore);
      await owner.ensureIdentity();
      await sari.ensureIdentity();
      await owner.enableEncryption('g1');
      await sari.refreshGroup('g1');
      await sari.fetchMyKeys('g1');
      final oldRow = await owner.sealRow('transactions', txRow('t1', 'g1'));
      await owner.rotateKey('g1'); // version 2 now
      final newRow = await owner.sealRow('transactions', txRow('t2', 'g1'));
      await sari.fetchMyKeys('g1');

      // Sari reinstalls: fresh store, new identity.
      sariStore = MemoryE2eeKeyStore();
      sari = phone('sari', cloud, sariStore);
      await sari.ensureIdentity();
      await sari.refreshGroup('g1');
      expect(
        await sari.fetchMyKeys('g1'),
        isFalse,
      ); // old envelopes are not for her
      expect(await sari.stateOf('g1'), GroupEncryptionState.waitingForKey);

      expect(await owner.shareMissingKeys('g1'), 2); // both versions
      expect(await sari.fetchMyKeys('g1'), isTrue);
      expect((await sari.openRow('transactions', oldRow))['id'], 't1');
      expect((await sari.openRow('transactions', newRow))['id'], 't2');
      expect(owner.keyChanges, hasLength(1)); // Sari's key changed
      expect(owner.keyChanges.single.userId, 'sari');
    },
  );

  test('removing a member and rotating keeps the new data from them', () async {
    final owner = phone('owner', cloud);
    final sari = phone('sari', cloud);
    await owner.ensureIdentity();
    await sari.ensureIdentity();
    await owner.enableEncryption('g1');
    await sari.refreshGroup('g1');
    await sari.fetchMyKeys('g1');
    final before = await owner.sealRow('transactions', txRow('t1', 'g1'));

    cloud.members['g1']!.remove('sari');
    await owner.rotateKey('g1');
    expect(cloud.info['g1']!.keyVersion, 2);
    final after = await owner.sealRow('transactions', txRow('t2', 'g1'));
    expect(after['key_version'], 2);

    await sari.refreshGroup('g1');
    expect(await sari.fetchMyKeys('g1'), isFalse);
    // She can still read what she was always allowed to read…
    expect((await sari.openRow('transactions', before))['id'], 't1');
    // …but not what was written after she left.
    expect(
      () => sari.openRow('transactions', after),
      throwsA(isA<GroupKeyUnavailable>()),
    );
  });

  test('keys are only accepted from someone who is in the Group', () async {
    final owner = phone('owner', cloud);
    final sari = phone('sari', cloud);
    await owner.ensureIdentity();
    await sari.ensureIdentity();
    await owner.enableEncryption('g1');
    cloud.members['g1']!.remove('owner'); // sender is not a member (any more)
    await sari.refreshGroup('g1');
    expect(await sari.fetchMyKeys('g1'), isFalse);
  });

  test('a changed public key is noticed', () async {
    final owner = phone('owner', cloud);
    var sari = phone('sari', cloud);
    await owner.ensureIdentity();
    await sari.ensureIdentity();
    await owner.enableEncryption('g1');
    sari = phone('sari', cloud); // new phone, new identity
    await sari.ensureIdentity();
    await owner.shareMissingKeys('g1');
    expect(owner.keyChanges, hasLength(1));
    expect(owner.keyChanges.single.userId, 'sari');
    expect(
      owner.keyChanges.single.oldFingerprint,
      isNot(owner.keyChanges.single.newFingerprint),
    );
  });

  test(
    'nothing but ciphertext and public keys is ever on the server',
    () async {
      final owner = phone('owner', cloud);
      final sari = phone('sari', cloud);
      await owner.ensureIdentity();
      await sari.ensureIdentity();
      await owner.enableEncryption('g1');
      final all = [
        ...cloud.pubs.values,
        ...cloud.envelopes.map((e) => e.wrappedKey),
      ].join();
      // wrapped keys are opaque blobs; there is no plain key anywhere
      expect(
        cloud.envelopes,
        hasLength(2),
      ); // one for each member, owner included
      expect(all, isNot(contains('e2ee')));
    },
  );

  test('wipe forgets keys on this phone', () async {
    final owner = phone('owner', cloud);
    await owner.ensureIdentity();
    await owner.enableEncryption('g1');
    await owner.wipe();
    expect(await owner.stateOf('g1'), GroupEncryptionState.off);
  });

  test('the fingerprint of my own key is stable and readable', () async {
    final owner = phone('owner', cloud);
    await owner.ensureIdentity();
    final f = await owner.myFingerprint;
    expect(f, await owner.myFingerprint);
    expect(f.length, 24);
  });
}

void scopedStoreTests() {
  test('two accounts on one phone never share keys', () async {
    final inner = MemoryE2eeKeyStore();
    final a = ScopedE2eeKeyStore(inner, 'alice');
    final b = ScopedE2eeKeyStore(inner, 'bob');
    await a.write('e2ee.identity.private', 'A-SECRET');
    expect(await b.read('e2ee.identity.private'), isNull);
    expect(await a.read('e2ee.identity.private'), 'A-SECRET');
    expect(await a.keys(), ['e2ee.identity.private']);
    expect(await b.keys(), isEmpty);
    await b.delete('e2ee.identity.private'); // does not touch Alice
    expect(await a.read('e2ee.identity.private'), 'A-SECRET');
  });
}

void rotationOnLeaveTests() {
  late FakeE2eeCloud cloud;
  setUp(() => cloud = FakeE2eeCloud()..members['g1'] = ['owner', 'sari']);

  test('a member who left is noticed and the key rotates once', () async {
    final owner = phone('owner', cloud);
    final sari = phone('sari', cloud);
    await owner.ensureIdentity();
    await sari.ensureIdentity();
    await owner.enableEncryption('g1');
    expect(await owner.rotateIfMembersLeft('g1'), isFalse); // nobody left

    cloud.members['g1']!.remove('sari');
    expect(await owner.rotateIfMembersLeft('g1'), isTrue);
    expect(cloud.info['g1']!.keyVersion, 2);
    expect(await owner.rotateIfMembersLeft('g1'), isFalse); // only once
  });

  test('another member sharing keys does not hide a pending removal', () async {
    final owner = phone('owner', cloud);
    final sari = phone('sari', cloud);
    await owner.ensureIdentity();
    await sari.ensureIdentity();
    await owner.enableEncryption('g1');
    await sari.refreshGroup('g1');
    await sari.fetchMyKeys('g1');
    await sari.shareMissingKeys('g1'); // snapshot taken with both members

    cloud.members['g1']!.add('budi');
    cloud.members['g1']!.remove('sari');
    final budi = phone('budi', cloud);
    await budi.ensureIdentity();
    await owner.shareMissingKeys(
      'g1',
    ); // serves Budi; must not forget Sari left
    expect(await owner.rotateIfMembersLeft('g1'), isTrue);
  });
}

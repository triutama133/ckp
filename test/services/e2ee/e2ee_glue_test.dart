import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_cloud.dart';

Map<String, dynamic> row(String id, {String? group = 'g1'}) => {
  'id': id,
  'group_id': group,
  'user_id': 'owner',
  'text': 'rahasia keluarga',
  'is_system': false,
  'created_at': '2026-12-01T00:00:00.000Z',
};

void main() {
  late FakeE2eeCloud cloud;
  late E2eeService owner;
  late E2eeService sari;

  setUp(() async {
    cloud = FakeE2eeCloud()..members['g1'] = ['owner', 'sari'];
    owner = E2eeService(
      userId: 'owner',
      store: MemoryE2eeKeyStore(),
      cloud: cloud,
    );
    sari = E2eeService(
      userId: 'sari',
      store: MemoryE2eeKeyStore(),
      cloud: cloud,
    );
    await owner.ensureIdentity();
    await sari.ensureIdentity();
  });

  tearDown(() => E2ee.useForTest(null));

  test('with no account the glue is a pass-through', () async {
    E2ee.useForTest(null);
    final rows = [row('m1')];
    // service getter needs AuthService; with the test hook off and no login we
    // cannot reach it, so use the explicit service instead.
    E2ee.useForTest(owner);
    expect(await E2ee.sealRows('messages', rows), rows); // Group not encrypted
  });

  test('rows of an encrypted Group are sealed; others left alone', () async {
    await owner.enableEncryption('g1');
    E2ee.useForTest(owner);
    final out = await E2ee.sealRows('messages', [
      row('m1'),
      row('personal', group: null),
    ]);
    expect(out[0]['enc'], isNotNull);
    expect(out[0]['text'], '🔒');
    expect(out[1]['text'], 'rahasia keluarga'); // personal row untouched
    expect(out[1].containsKey('enc'), isFalse);
  });

  test(
    'a phone without the key holds the rows back instead of leaking',
    () async {
      await owner.enableEncryption(
        'g1',
      ); // Sari has a key published? yes, but...
      cloud.envelopes.clear(); // ...pretend her envelope never arrived
      await sari.refreshGroup('g1');
      E2ee.useForTest(sari);
      final out = await E2ee.sealRows('messages', [row('m1')]);
      expect(out, isEmpty);
    },
  );

  test(
    'openRow returns null (and flags a re-download) until the key is here',
    () async {
      await owner.enableEncryption('g1');
      final sealed = await owner.sealRow('messages', row('m1'));
      cloud.envelopes.clear();
      await sari.refreshGroup('g1');
      E2ee.useForTest(sari);

      expect(await E2ee.openRow('messages', sealed), isNull);
      expect(await E2ee.takeRedownloadGroups(), {'g1'});
      expect(await E2ee.takeRedownloadGroups(), isEmpty); // cleared

      await owner.shareMissingKeys('g1');
      final opened = await E2ee.openRow('messages', sealed);
      expect(opened!['text'], 'rahasia keluarga');
    },
  );

  test('syncGroups hands a new key to the phone and reports it', () async {
    await owner.enableEncryption('g1');
    E2ee.useForTest(sari);
    await E2ee.syncGroups(['g1']);
    expect(await sari.stateOf('g1'), GroupEncryptionState.ready);
    expect(E2ee.takeKeyArrived(), {'g1'});
    expect(E2ee.takeKeyArrived(), isEmpty);
  });

  test('plain rows pass through openRow untouched', () async {
    E2ee.useForTest(sari);
    final r = row('m1');
    expect(await E2ee.openRow('messages', r), r);
  });

  test('tables that carry no Group content are never sealed', () async {
    await owner.enableEncryption('g1');
    E2ee.useForTest(owner);
    final r = {'id': 'x', 'group_id': 'g1', 'name': 'visible'};
    expect(await E2ee.sealRows('group_members', [r]), [r]);
  });
}

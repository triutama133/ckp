import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_storage.dart';
import 'package:catatan_keuangan_pintar/widgets/group_encryption_card.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../services/e2ee/fake_cloud.dart';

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

  Future<void> show(
    WidgetTester t,
    E2eeService as, {
    required bool isOwner,
  }) async {
    E2ee.useForTest(as);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: GroupEncryptionCard(
            groupId: 'g1',
            isOwner: isOwner,
            memberIds: const {'owner', 'sari'},
            nameOf: (id) => id,
          ),
        ),
      ),
    );
    await t.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await t.pump();
  }

  testWidgets('not encrypted: owner sees the button, a member does not', (
    t,
  ) async {
    await show(t, owner, isOwner: true);
    expect(find.text('Aktifkan enkripsi'), findsOneWidget);

    await show(t, sari, isOwner: false);
    expect(find.text('Aktifkan enkripsi'), findsNothing);
    expect(find.textContaining('Pemilik grup'), findsOneWidget);
  });

  testWidgets('encrypted with the key: says so and offers the safety number', (
    t,
  ) async {
    await t.runAsync(() => owner.enableEncryption('g1'));
    await show(t, owner, isOwner: true);
    expect(find.text('Terenkripsi end-to-end'), findsOneWidget);
    expect(find.text('Nomor keamanan saya'), findsOneWidget);
    expect(find.text('Aktifkan enkripsi'), findsNothing);
  });

  testWidgets('encrypted without the key yet: waits and can check again', (
    t,
  ) async {
    await t.runAsync(() => owner.enableEncryption('g1'));
    // Sari's phone has not collected the key.
    await show(t, sari, isOwner: false);
    expect(find.text('Menunggu kunci'), findsOneWidget);
    expect(find.text('Periksa lagi'), findsOneWidget);
  });
}

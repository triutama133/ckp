// Live check of Group encryption against the real Supabase project.
//
// NOT part of `flutter test` (it lives outside test/). It signs up two
// throwaway accounts with made-up addresses, runs the whole flow, then deletes
// both accounts with the delete-user Edge Function.
//
//   flutter test test_live/e2ee_live_test.dart
import 'dart:io';
import 'dart:math';

import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_storage.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/supabase_e2ee_cloud.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, String> readEnv() {
  final out = <String, String>{};
  for (final l in File('.env.client').readAsLinesSync()) {
    final i = l.indexOf('=');
    if (i > 0 && !l.startsWith('#')) {
      out[l.substring(0, i).trim()] = l.substring(i + 1).trim();
    }
  }
  return out;
}

String randomPassword() {
  final r = Random.secure();
  const chars = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  return List.generate(24, (_) => chars[r.nextInt(chars.length)]).join();
}

void step(String s) => stdout.writeln('  • $s');

void main() {
  final env = readEnv();
  final url = env['SUPABASE_URL']!;
  final key = env['SUPABASE_ANON_KEY']!;
  final stamp = DateTime.now().millisecondsSinceEpoch;
  final emailA = 'e2ee.check.$stamp.a@example.com';
  final emailB = 'e2ee.check.$stamp.b@example.com';
  final passA = randomPassword();
  final passB = randomPassword();

  SupabaseClient? clientA;
  SupabaseClient? clientB;
  String? uidA;
  String? uidB;
  final gid = 'g_e2ee_check_$stamp';

  Future<String?> signUp(SupabaseClient c, String email, String pass) async {
    final res = await c.auth.signUp(email: email, password: pass);
    if (res.session == null) {
      final signIn = await c.auth.signInWithPassword(
        email: email,
        password: pass,
      );
      return signIn.user?.id;
    }
    return res.user?.id;
  }

  tearDownAll(() async {
    stdout.writeln('--- cleanup');
    for (final entry in {'B': clientB, 'A': clientA}.entries) {
      final c = entry.value;
      if (c == null || c.auth.currentSession == null) continue;
      try {
        final res = await c.functions.invoke('delete-user');
        stdout.writeln('  delete-user ${entry.key}: HTTP ${res.status}');
      } catch (e) {
        stdout.writeln('  delete-user ${entry.key} failed: $e');
      }
    }
    stdout.writeln(
      '  leftovers to remove by hand if any: user_keys / '
      'group_key_envelopes rows for user ids $uidA and $uidB',
    );
  });

  test(
    'two real accounts, one encrypted Group, end to end',
    () async {
      final a = clientA = SupabaseClient(
        url,
        key,
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
        ),
      );
      final b = clientB = SupabaseClient(
        url,
        key,
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
        ),
      );

      step('sign up A and B');
      uidA = await signUp(a, emailA, passA);
      uidB = await signUp(b, emailB, passB);
      expect(
        uidA,
        isNotNull,
        reason: 'A could not sign in (email confirmation required?)',
      );
      expect(
        uidB,
        isNotNull,
        reason: 'B could not sign in (email confirmation required?)',
      );

      for (final (c, id, em) in [(a, uidA!, emailA), (b, uidB!, emailB)]) {
        final row = await c
            .from('users')
            .select('id')
            .eq('id', id)
            .maybeSingle();
        if (row == null) {
          await c.from('users').insert({
            'id': id,
            'email': em,
            'full_name': 'E2EE check',
          });
          step('created users row for $id');
        }
      }

      step('A creates a Group and adds B');
      await a.from('groups').insert({
        'id': gid,
        'name': 'E2EE check',
        'created_by': uidA,
      });
      await a.from('group_members').insert([
        {
          'id': 'gm_${gid}_$uidA',
          'group_id': gid,
          'user_id': uidA,
          'role': 'owner',
          'status': 'accepted',
        },
        {
          'id': 'gm_${gid}_$uidB',
          'group_id': gid,
          'user_id': uidB,
          'role': 'member',
          'status': 'accepted',
        },
      ]);

      final sa = E2eeService(
        userId: uidA!,
        store: MemoryE2eeKeyStore(),
        cloud: SupabaseE2eeCloud(a),
      );
      final sb = E2eeService(
        userId: uidB!,
        store: MemoryE2eeKeyStore(),
        cloud: SupabaseE2eeCloud(b),
      );
      await sa.ensureIdentity();
      await sb.ensureIdentity();
      step('both published a public key');

      // A plaintext row before encryption works as before.
      await a.from('transactions').insert({
        'id': 'tx_plain_$stamp',
        'amount': 1000,
        'date': DateTime.now().toUtc().toIso8601String(),
        'group_id': gid,
        'user_id': uidA,
        'scope': 'shared',
        'description': 'before encryption',
      });
      step('a readable row is accepted while the Group is not encrypted');

      step('A turns encryption on');
      await sa.enableEncryption(gid);
      expect(await sa.stateOf(gid), GroupEncryptionState.ready);

      await sb.refreshGroup(gid);
      expect(await sb.stateOf(gid), GroupEncryptionState.waitingForKey);
      step('B sees the Group is encrypted and is waiting for the key');
      expect(await sb.fetchMyKeys(gid), isTrue);
      expect(await sb.stateOf(gid), GroupEncryptionState.ready);
      step('B received the key');

      // A readable upload must now be refused by the database.
      Object? refused;
      try {
        await a.from('transactions').insert({
          'id': 'tx_plain2_$stamp',
          'amount': 2000,
          'date': DateTime.now().toUtc().toIso8601String(),
          'group_id': gid,
          'user_id': uidA,
          'scope': 'shared',
          'description': 'must be refused',
        });
      } catch (e) {
        refused = e;
      }
      expect(
        refused,
        isNotNull,
        reason: 'server accepted a readable row for an encrypted Group',
      );
      step('the database refuses a readable row for the encrypted Group');

      // A seals and uploads; the server must not hold the readable text.
      final sealed = await sa.sealRow('transactions', {
        'id': 'tx_sealed_$stamp',
        'amount': 54321,
        'date': '2026-12-12T00:00:00.000Z',
        'group_id': gid,
        'user_id': uidA,
        'scope': 'shared',
        'description': 'rahasia keluarga',
        'category': 'Makan',
        'type': 'expense',
        'is_income': false,
        'currency': 'IDR',
      });
      await a.from('transactions').insert(sealed);
      final stored = await a
          .from('transactions')
          .select()
          .eq('id', 'tx_sealed_$stamp')
          .single();
      final dump = stored.toString();
      expect(dump.contains('rahasia'), isFalse);
      expect(dump.contains('54321'), isFalse);
      expect(stored['enc'], isNotNull);
      step('A uploaded a sealed row; the server copy has no amount or text');

      // B downloads and opens it.
      final fromB = await b
          .from('transactions')
          .select()
          .eq('id', 'tx_sealed_$stamp')
          .single();
      final opened = await sb.openRow(
        'transactions',
        Map<String, dynamic>.from(fromB),
      );
      expect(opened['description'], 'rahasia keluarga');
      expect((opened['amount'] as num).toDouble(), 54321);
      step('B downloaded it and read the real amount and text');

      // B writes a chat message; A reads it.
      final msg = await sb.sealRow('messages', {
        'id': 'msg_$stamp',
        'group_id': gid,
        'user_id': uidB,
        'text': 'halo dari B',
        'is_system': false,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      await b.from('messages').insert(msg);
      final msgFromA = await a
          .from('messages')
          .select()
          .eq('id', 'msg_$stamp')
          .single();
      expect(msgFromA.toString().contains('halo dari B'), isFalse);
      final msgOpen = await sa.openRow(
        'messages',
        Map<String, dynamic>.from(msgFromA),
      );
      expect(msgOpen['text'], 'halo dari B');
      step(
        'B sent a chat message; the server copy is sealed and A can read it',
      );

      // An outsider cannot read anything.
      final c = SupabaseClient(
        url,
        key,
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
        ),
      );
      final emailC = 'e2ee.check.$stamp.c@example.com';
      final passC = randomPassword();
      final uidC = await signUp(c, emailC, passC);
      if (uidC != null) {
        final rows = await c.from('transactions').select().eq('group_id', gid);
        expect((rows as List), isEmpty);
        final envs = await c
            .from('group_key_envelopes')
            .select()
            .eq('group_id', gid);
        expect((envs as List), isEmpty);
        step('an outsider sees no rows and no key envelopes');
        try {
          await c.functions.invoke('delete-user');
        } catch (_) {}
      }

      // A removes B: key rotates, B cannot get the new key.
      await a
          .from('group_members')
          .update({
            'status': 'removed',
            'deleted_at': DateTime.now().toUtc().toIso8601String(),
          })
          .eq('id', 'gm_${gid}_$uidB');
      expect(await sa.rotateIfMembersLeft(gid), isTrue);
      expect(await sa.currentVersion(gid), 2);
      step('A removed B; the key moved to version 2');
      await sb.refreshGroup(gid);
      expect(await sb.fetchMyKeys(gid), isFalse);
      final after = await sa.sealRow('messages', {
        'id': 'msg2_$stamp',
        'group_id': gid,
        'user_id': uidA,
        'text': 'B should not read this',
        'is_system': false,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      await a.from('messages').insert(after);
      var bReads = true;
      try {
        final row = await b
            .from('messages')
            .select()
            .eq('id', 'msg2_$stamp')
            .maybeSingle();
        if (row == null) {
          bReads = false; // removed members cannot even download it
        } else {
          await sb.openRow('messages', Map<String, dynamic>.from(row));
        }
      } on GroupKeyUnavailable {
        bReads = false;
      }
      expect(bReads, isFalse);
      step('after removal B cannot read what A writes');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/invite_link.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

void main() {
  setUpAll(() => SharedPreferences.setMockInitialValues({}));

  test('a link we build is read back to the same code', () {
    final link = inviteLinkFor('abc-123_XYZ');
    expect(inviteTokenFrom(Uri.parse(link)), 'abc-123_XYZ');
  });

  test('reads both the host form and the path form', () {
    expect(inviteTokenFrom(Uri.parse('ckp://invite?token=t1')), 't1');
    expect(inviteTokenFrom(Uri.parse('ckp:///invite?token=t2')), 't2');
  });

  test('ignores other links and empty codes', () {
    expect(inviteTokenFrom(Uri.parse('https://invite?token=t')), isNull);
    expect(inviteTokenFrom(Uri.parse('ckp://invite')), isNull);
    expect(inviteTokenFrom(Uri.parse('ckp://invite?token=%20')), isNull);
    expect(inviteTokenFrom(Uri.parse('ckp://other?token=t')), isNull);
  });

  test('a waiting invite is handed over once', () {
    PendingInvite.set('t9');
    expect(PendingInvite.take(), 't9');
    expect(PendingInvite.take(), isNull);
  });

  test('the shared message carries the link and the typed code', () async {
    await LocaleService.instance.set(AppLanguage.id);
    final msg = inviteMessage('t_abc', groupName: 'Keluarga');
    expect(msg, contains('ckp://invite?token=t_abc'));
    expect(msg, contains('t_abc'));
    expect(msg, contains('"Keluarga"'));
    expect(msg, contains('Kamu diundang'));
    expect(inviteMessage('t_abc'), contains('grup keuangan'));
  });

  test('the shared message is in English when the app is', () async {
    await LocaleService.instance.set(AppLanguage.en);
    try {
      final msg = inviteMessage('t_abc', groupName: 'Family');
      expect(msg, contains('You are invited to the group "Family"'));
      expect(msg, contains('ckp://invite?token=t_abc'));
      expect(msg, isNot(contains('Kamu')));
      expect(inviteMessage('t_abc'), contains('a finance group'));
    } finally {
      await LocaleService.instance.set(AppLanguage.id);
    }
  });
}

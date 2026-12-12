import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/account_picker.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';

Account acct(String id, String name) =>
    Account(id: id, name: name, type: 'bank', createdAt: DateTime(2026));

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'https://example.supabase.co',
      anonKey: 'test-anon-key',
      authOptions: const FlutterAuthClientOptions(autoRefreshToken: false),
    );
  });

  group('normalizeAccounts', () {
    test('keeps the first account of each id, in order', () {
      final out = normalizeAccounts([
        acct('a', 'BRI'),
        acct('b', 'Cash'),
        acct('a', 'BRI (Group copy)'),
      ]);
      expect(out.map((a) => a.id), ['a', 'b']);
      expect(out.first.name, 'BRI');
    });

    test('an empty list stays empty', () {
      expect(normalizeAccounts([]), isEmpty);
    });
  });

  group('resolveAccountTarget', () {
    test('nothing picked keeps the goal the caller had', () {
      expect(resolveAccountTarget(null, 'g1'), (null, 'g1'));
      expect(resolveAccountTarget('', null), (null, null));
    });

    test('the Unassigned placeholder means no account', () {
      final id = DBService.virtualUnassignedAccountId;
      expect(resolveAccountTarget(id, 'g1'), (null, 'g1'));
      expect(resolveAccountTarget('$id:group9', null), (null, null));
    });

    test('a saving_ entry becomes its goal and no account', () {
      expect(resolveAccountTarget('saving_haji', 'other'), (null, 'haji'));
    });

    test('a real account is kept with the caller goal', () {
      expect(resolveAccountTarget('bank-1', 'g1'), ('bank-1', 'g1'));
      expect(resolveAccountTarget('bank-1', null), ('bank-1', null));
    });
  });
}

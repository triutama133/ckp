import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/services/group_notification_text.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

void main() {
  setUp(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
  });
  tearDown(() => LocaleService.instance.set(AppLanguage.id));

  test('English readers get the known group sentences in English', () async {
    await LocaleService.instance.set(AppLanguage.en);
    expect(
      GroupNotificationText.body('Budi menambahkan transaksi Rp 35.000'),
      'Budi added a transaction of Rp 35.000',
    );
    expect(
      GroupNotificationText.body('Siti Aminah menghapus akun "BCA"'),
      'Siti Aminah deleted account "BCA"',
    );
    expect(
      GroupNotificationText.body('Anggota keluar dari grup'),
      'A member left the group',
    );
    expect(
      GroupNotificationText.body('Budi membeli emas 2,5 gram'),
      'Budi bought 2,5 grams of gold',
    );
    expect(
      GroupNotificationText.title('Akun Grup Diperbarui'),
      'Group accounts updated',
    );
  });

  test('unknown text and Indonesian readers are left alone', () async {
    await LocaleService.instance.set(AppLanguage.en);
    expect(GroupNotificationText.body('Budi: makan enak'), 'Budi: makan enak');
    await LocaleService.instance.set(AppLanguage.id);
    expect(
      GroupNotificationText.body('Budi menghapus akun "BCA"'),
      'Budi menghapus akun "BCA"',
    );
  });
}

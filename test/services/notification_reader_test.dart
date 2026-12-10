import 'package:flutter_test/flutter_test.dart';
import 'package:catatan_keuangan_pintar/services/notification_tx_parser.dart';

ParsedNotificationTx? parse(
  String title,
  String body, {
  String pkg = 'id.dana',
}) => parseBankNotification(
  packageName: pkg,
  appName: '',
  title: title,
  body: body,
);

void main() {
  group('keeps real transactions', () {
    test('QRIS payment is an expense with merchant', () {
      final p = parse(
        'Pembayaran berhasil',
        'QRIS ke Warung Bu Tini sebesar Rp25.000',
      );
      expect(p, isNotNull);
      expect(p!.amount, 25000);
      expect(p.isIncome, isFalse);
      expect(p.merchant?.toLowerCase(), contains('warung'));
    });

    test('incoming transfer is income', () {
      final p = parse(
        'Uang masuk',
        'Transfer masuk Rp1.500.000 dari Budi',
        pkg: 'id.co.bri.brimo',
      );
      expect(p, isNotNull);
      expect(p!.isIncome, isTrue);
      expect(p.amount, 1500000);
    });

    test('a merchant with "otp" inside the word is not rejected as an OTP', () {
      final p = parse(
        'Pembayaran berhasil',
        'Pembayaran di Hotpot Kita Rp180.000 berhasil',
      );
      expect(p, isNotNull);
      expect(p!.amount, 180000);
    });

    test('"Top up to" wording is not a promo', () {
      final p = parse('Top up berhasil', 'Top up to GoPay Rp200.000 berhasil');
      expect(p, isNotNull);
    });

    test(
      'credit-card payment is not income just because of "kartu kredit"',
      () {
        final p = parse(
          'Pembayaran kartu kredit',
          'Pembayaran kartu kredit Rp1.200.000 berhasil',
        );
        expect(p, isNotNull);
        expect(p!.isIncome, isFalse);
      },
    );
  });

  group('ignores what it must not read', () {
    test('OTP, promo, and reminders', () {
      expect(
        parse('Kode OTP', 'Kode OTP kamu 482913. Jangan bagikan ke siapapun'),
        isNull,
      );
      expect(
        parse('Promo', 'Diskon 50% semua menu, cashback hingga Rp50.000'),
        isNull,
      );
      expect(
        parse(
          'Tagihan',
          'Jangan lupa bayar tagihan Rp300.000 jatuh tempo besok',
        ),
        isNull,
      );
    });

    test('chatter without an amount or confirmation', () {
      expect(parse('Halo', 'Selamat datang kembali di aplikasi'), isNull);
      expect(parse('Info', 'Saldo kamu diperbarui'), isNull);
    });
  });
}

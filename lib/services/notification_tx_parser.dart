import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_utils.dart';

class ParsedNotificationTx {
  final double amount;
  final String currency;
  final bool isIncome;
  final String type; // 'expense' | 'income'
  final String? merchant;
  final String sourceApp;
  final String? accountHint;

  const ParsedNotificationTx({
    required this.amount,
    required this.currency,
    required this.isIncome,
    required this.type,
    this.merchant,
    required this.sourceApp,
    this.accountHint,
  });
}

/// Known Indonesian & global banking/e-wallet app display hints by Android package.
const Map<String, String> knownFinanceAppNames = {
  'com.gojek.app': 'GoPay',
  'com.gopay.app': 'GoPay',
  'ovo.id': 'OVO',
  'id.dana': 'DANA',
  'com.shopee.id': 'ShopeePay',
  'com.shopeepay.id': 'ShopeePay',
  'com.bca': 'BCA',
  'com.bca.mybca.omni.android': 'myBCA',
  'id.bmri.livin': 'Livin Mandiri',
  'id.co.bri.brimo': 'BRImo',
  'src.com.bni': 'BNI',
  'id.bni.wondr': 'wondr BNI',
  'id.co.cimbniaga.mobile.android': 'OCTO Mobile',
  'com.btpn.dc': 'Jenius',
  'id.co.bankbkemobile.digitalbank': 'SeaBank',
  'com.jago.digitalBanking': 'Bank Jago',
  'com.bcadigital.blu': 'blu BCA',
  'com.telkom.mwallet': 'LinkAja',
  'com.grabtaxi.passenger': 'Grab',
  'com.paypal.android.p2pmobile': 'PayPal',
  'com.transferwise.android': 'Wise',
  'com.revolut.revolut': 'Revolut',
  'com.google.android.apps.walletnfcrel': 'Google Wallet',
};

/// Rejects OTPs, security codes, promotional blasts, and extracts confirmed
/// incoming/outgoing payment alerts on-device.
ParsedNotificationTx? parseBankNotification({
  required String packageName,
  required String appName,
  required String title,
  required String body,
}) {
  final combined = '$title\n$body'.trim();
  if (combined.isEmpty) return null;
  final lower = combined.toLowerCase();

  // Stage 1: Hard-reject OTP, PIN, verification, and marketing/promo blasts.
  const rejectCues = [
    'otp',
    'kode verifikasi',
    'verification code',
    'jangan bagikan',
    'jangan berikan',
    'do not share',
    'rahasia',
    'kadaluarsa',
    'expired in',
    'promo',
    'diskon',
    'voucher',
    'kupon',
    'gratis ongkir',
    'cashback hingga',
    'cashback s/d',
    'menangkan',
    'undian',
    'bunga 0%',
    'cicilan 0%',
    'penawaran',
    'yuk bayar',
    'jangan lupa bayar',
    'tagihan jatuh tempo',
  ];
  // Whole-word match, so "otp" cannot reject "Hotpot" and "up to" cannot
  // reject "Top up to GoPay".
  bool has(String cue) =>
      RegExp('(?<![a-z0-9])${RegExp.escape(cue)}(?![a-z0-9])').hasMatch(lower);
  if (rejectCues.any(has)) return null;

  // Stage 2: Require an explicit completed transaction confirmation cue.
  const txCues = [
    'berhasil',
    'sukses',
    'pembayaran',
    'transaksi',
    'transfer',
    'qris',
    'debit',
    'kredit',
    'diterima',
    'terima saldo',
    'saldo masuk',
    'uang masuk',
    'top up',
    'dibayar',
    'terkirim',
    'paid',
    'payment',
    'received',
    'debited',
    'credited',
    'spent',
    'charged',
  ];
  if (!txCues.any(lower.contains)) return null;

  // Stage 3: Extract currency + numeric amount (must be positive, e.g. >= 100 for IDR or > 0).
  final currency = parseCurrencyCode(combined) ?? CurrencyService.instance.code;
  double? amount;

  final currencyAmt = RegExp(
    r'(?:rp\.?\s*|idr\s*|usd\s*|\$\s*)(\d[\d.,]*)',
    caseSensitive: false,
  ).firstMatch(combined);
  if (currencyAmt != null) {
    amount = parseFlexibleAmount(currencyAmt.group(1)!);
  }
  amount ??= parseAmount(combined);
  if (amount == null || amount <= 0) return null;

  // Ignore tiny 4-6 digit codes without currency context or improbable micro decimals for IDR.
  if (currency == 'IDR' &&
      amount < 100 &&
      !lower.contains('rp') &&
      !lower.contains('idr')) {
    return null;
  }

  // Stage 4: Classify incoming vs outgoing transaction.
  const incomeCues = [
    'diterima',
    'terima saldo',
    'saldo masuk',
    'uang masuk',
    'transfer masuk',
    'top up berhasil',
    'topup berhasil',
    'isi saldo berhasil',
    'dikredit',
    'credited',
    'received',
    'refund',
    'cashback rp',
  ];
  const expenseCues = [
    'pembayaran',
    'qris',
    'debit',
    'debited',
    'transfer ke',
    'transfer keluar',
    'kirim ke',
    'bayar ke',
    'dibayar',
    'spent',
    'paid',
    'charged',
    'purchase',
    'pembelian',
  ];

  final looksIncome = incomeCues.any(lower.contains);
  final looksExpense = expenseCues.any(lower.contains);
  final isIncome = looksIncome && !looksExpense;

  // Stage 5: Extract clean merchant / counterparty label when present.
  String? merchant;
  final merchantPatterns = [
    RegExp(
      r'(?:di|ke|kepada|penerima|merchant|at|to|from|dari)\s*[:\-]?\s*([A-Za-z0-9][A-Za-z0-9\s&\.\-]{1,32}?)(?=\s+(?:sebesar|senilai|rp|idr|usd|\d|berhasil|sukses|via|pakai|pada|tanggal)|[.,!?\n]|$)',
      caseSensitive: false,
    ),
  ];
  for (final p in merchantPatterns) {
    final m = p.firstMatch(combined);
    if (m != null) {
      final candidate = m.group(1)!.trim();
      final candLow = candidate.toLowerCase();
      if (candidate.length >= 2 &&
          candLow != 'qris' &&
          candLow != 'rekening' &&
          candLow != 'saldo') {
        merchant = candidate;
        break;
      }
    }
  }

  final resolvedApp =
      knownFinanceAppNames[packageName] ??
      (appName.trim().isNotEmpty ? appName.trim() : packageName);

  return ParsedNotificationTx(
    amount: amount,
    currency: currency,
    isIncome: isIncome,
    type: isIncome ? 'income' : 'expense',
    merchant: merchant,
    sourceApp: resolvedApp,
    accountHint: resolvedApp,
  );
}

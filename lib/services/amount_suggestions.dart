import 'package:catatan_keuangan_pintar/services/db_service.dart';

const _fillerWords = {
  'beli',
  'bayar',
  'buat',
  'untuk',
  'dari',
  'ke',
  'di',
  'dan',
  'yang',
  'tadi',
  'kemarin',
  'hari',
  'ini',
  'pakai',
  'pake',
  'dengan',
  'sama',
  'the',
  'for',
  'and',
  'with',
  'bought',
  'paid',
  'pay',
  'buy',
  'lagi',
  'udah',
  'sudah',
};

List<String> _wordsOf(String text) => [
  for (final w in text.toLowerCase().split(RegExp(r'[^a-z]+')))
    if (w.length >= 3 && !_fillerWords.contains(w)) w,
];

/// The amounts this person has paid before for what [text] is about ("beli
/// token listrik" → the token amounts they bought earlier), most frequent
/// first, newest first among equals. Offered as one-tap answers when a message
/// has no amount. [history] is newest first.
List<double> amountsFor(
  String text,
  List<TransactionModel> history, {
  int limit = 3,
}) {
  final words = _wordsOf(text);
  if (words.isEmpty) return const [];
  final count = <double, int>{};
  final firstSeen = <double, int>{};
  for (var i = 0; i < history.length; i++) {
    final t = history[i];
    if (t.amount <= 0 || t.type == 'transfer_in' || t.type == 'transfer_out') {
      continue;
    }
    final seen = _wordsOf('${t.description ?? ''} ${t.category ?? ''}').toSet();
    if (!words.any(seen.contains)) continue;
    count[t.amount] = (count[t.amount] ?? 0) + 1;
    firstSeen.putIfAbsent(t.amount, () => i);
  }
  final amounts = count.keys.toList()
    ..sort((a, b) {
      final byCount = count[b]!.compareTo(count[a]!);
      return byCount != 0 ? byCount : firstSeen[a]!.compareTo(firstSeen[b]!);
    });
  return amounts.take(limit).toList();
}

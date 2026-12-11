import 'package:catatan_keuangan_pintar/services/locale_service.dart';

/// Group activity notifications are written by the person who did something,
/// in Indonesian, and stored as plain text. The reader may use the app in
/// English, so the app translates the known sentences when it shows them.
/// Anything it does not recognise (for example a chat message) is shown as
/// it was written.
class GroupNotificationText {
  GroupNotificationText._();

  static const _titles = <String, String>{
    'Transaksi Grup Diperbarui': 'Group transactions updated',
    'Kategori Grup Diperbarui': 'Group categories updated',
    'Akun Grup Diperbarui': 'Group accounts updated',
    'Saldo Akun Grup Diperbarui': 'Group account balance updated',
    'Target Grup Diperbarui': 'Group goals updated',
    'Anggota Grup Diperbarui': 'Group members updated',
    'Peran Anggota Diperbarui': 'Member role updated',
    'Undangan Grup': 'Group invitation',
    'Progress Target Grup': 'Group goal progress',
    'Jenis Emas Grup Diperbarui': 'Group gold types updated',
    'Holdings Emas Grup Diperbarui': 'Group gold holdings updated',
    'Transaksi Emas Grup': 'Group gold transactions',
    'Grup Diperbarui': 'Group updated',
    'Kepemilikan Grup Berubah': 'Group ownership changed',
    'Notifikasi': 'Notification',
  };

  // Each entry: what follows the person's name, and its English version.
  // $1 is the first captured piece.
  static final _bodies = <(RegExp, String)>[
    (RegExp(r'^menambahkan transaksi (.+)$'), 'added a transaction of \$1'),
    (
      RegExp(r'^menghapus beberapa transaksi grup$'),
      'deleted several group transactions',
    ),
    (RegExp(r'^menambahkan kategori (".*")$'), 'added category \$1'),
    (RegExp(r'^mengubah kategori (".*")$'), 'changed category \$1'),
    (RegExp(r'^menghapus kategori (".*")$'), 'deleted category \$1'),
    (RegExp(r'^menambahkan akun (".*")$'), 'added account \$1'),
    (RegExp(r'^mengubah akun (".*")$'), 'changed account \$1'),
    (RegExp(r'^menghapus akun (".*")$'), 'deleted account \$1'),
    (RegExp(r'^memperbarui saldo akun (".*")$'), 'updated the balance of \$1'),
    (RegExp(r'^menambahkan target (".*")$'), 'added goal \$1'),
    (RegExp(r'^mengubah target (".*")$'), 'changed goal \$1'),
    (RegExp(r'^menghapus target (".*")$'), 'deleted goal \$1'),
    (RegExp(r'^memperbarui progress (".*")$'), 'updated the progress of \$1'),
    (RegExp(r'^menambahkan (.+) ke grup$'), 'added \$1 to the group'),
    (
      RegExp(r'^mengubah peran anggota grup menjadi (.+)$'),
      'changed a member role to \$1',
    ),
    (
      RegExp(r'^menghapus anggota dari grup$'),
      'removed a member from the group',
    ),
    (RegExp(r'^membuat undangan grup baru$'), 'created a new group invitation'),
    (RegExp(r'^menambahkan jenis emas (".*")$'), 'added gold type \$1'),
    (RegExp(r'^mengubah jenis emas (".*")$'), 'changed gold type \$1'),
    (RegExp(r'^menghapus jenis emas (".*")$'), 'deleted gold type \$1'),
    (
      RegExp(r'^memperbarui holdings emas grup$'),
      'updated the group gold holdings',
    ),
    (
      RegExp(r'^menghapus holdings emas grup$'),
      'deleted the group gold holdings',
    ),
    (RegExp(r'^membeli emas (.+) gram$'), 'bought \$1 grams of gold'),
    (RegExp(r'^menjual emas (.+) gram$'), 'sold \$1 grams of gold'),
    (
      RegExp(r'^menghapus transaksi emas grup$'),
      'deleted a group gold transaction',
    ),
    (RegExp(r'^membuat grup (".*")$'), 'created group \$1'),
    (
      RegExp(r'^mengubah detail grup (".*")$'),
      'changed the details of group \$1',
    ),
    (RegExp(r'^menghapus grup (".*")$'), 'deleted group \$1'),
    (RegExp(r'^keluar dari grup$'), 'left the group'),
    (RegExp(r'^memindahkan kepemilikan grup$'), 'transferred group ownership'),
  ];

  static final _verbStart = RegExp(
    r' (?=(?:menambahkan|menghapus|mengubah|memperbarui|membuat|membeli|menjual|keluar|memindahkan) )|'
    r' (?=keluar dari grup$)',
  );

  static String title(String text) {
    if (LocaleService.instance.isIndonesian) return text;
    return _titles[text] ?? text;
  }

  static String body(String text) {
    if (LocaleService.instance.isIndonesian) return text;
    for (final m in _verbStart.allMatches(text)) {
      final who = text.substring(0, m.start);
      final rest = text.substring(m.end);
      for (final (pattern, english) in _bodies) {
        final hit = pattern.firstMatch(rest);
        if (hit == null) continue;
        var out = english;
        for (var i = 1; i <= hit.groupCount; i++) {
          out = out.replaceAll('\$$i', hit.group(i) ?? '');
        }
        final name = who == 'Anggota' ? 'A member' : who;
        return '$name $out';
      }
    }
    return text;
  }
}

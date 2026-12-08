import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where an entry sits on the Menu page.
enum MenuGroup { catat, uang, pengaturan }

String menuGroupLabel(MenuGroup g) => switch (g) {
  MenuGroup.catat => 'Catat',
  MenuGroup.uang => 'Uang',
  MenuGroup.pengaturan => 'Pengaturan',
};

/// One thing the person can open from Beranda tiles or the Menu page.
class MenuItem {
  final String id;

  /// Full name, shown on the Menu page.
  final String title;

  /// Short name under a Beranda tile.
  final String tile;

  /// One line saying what is inside, in plain words.
  final String subtitle;
  final MenuGroup group;
  final IconData icon;
  final Color color;

  /// Extra words the search also matches.
  final List<String> keywords;

  const MenuItem({
    required this.id,
    required this.title,
    required this.tile,
    required this.subtitle,
    required this.group,
    required this.icon,
    required this.color,
    this.keywords = const [],
  });
}

/// The id of the last Beranda tile, which opens the Menu page.
const moreTileId = 'more';

const menuItems = <MenuItem>[
  MenuItem(
    id: 'chat',
    title: 'Catat lewat Chat',
    tile: 'Catat Chat',
    subtitle: 'Ketik atau ucapkan, aplikasi yang mencatat',
    group: MenuGroup.catat,
    icon: Icons.chat_bubble_rounded,
    color: Color(0xFF2E7D32),
    keywords: ['suara', 'ngobrol', 'struk', 'scan'],
  ),
  MenuItem(
    id: 'manual',
    title: 'Catat Manual',
    tile: 'Catat Manual',
    subtitle: 'Isi sendiri: jumlah, kategori, tanggal',
    group: MenuGroup.catat,
    icon: Icons.edit_note_rounded,
    color: Color(0xFF1565C0),
    keywords: ['formulir', 'input', 'tambah'],
  ),
  MenuItem(
    id: 'history',
    title: 'Riwayat Transaksi',
    tile: 'Riwayat',
    subtitle: 'Lihat, cari, dan ubah catatan yang sudah ada',
    group: MenuGroup.catat,
    icon: Icons.receipt_long_rounded,
    color: Color(0xFF3949AB),
    keywords: ['transaksi', 'catatan', 'hapus', 'edit'],
  ),
  MenuItem(
    id: 'categories',
    title: 'Kategori',
    tile: 'Kategori',
    subtitle: 'Atur kelompok pengeluaran dan pemasukan',
    group: MenuGroup.catat,
    icon: Icons.category_rounded,
    color: Color(0xFFEF6C00),
    keywords: ['kelompok', 'label'],
  ),
  MenuItem(
    id: 'accounts',
    title: 'Akun & Dompet',
    tile: 'Akun',
    subtitle: 'Rekening, tunai, dan dompet digital beserta saldonya',
    group: MenuGroup.uang,
    icon: Icons.account_balance_wallet_rounded,
    color: Color(0xFF0277BD),
    keywords: ['saldo', 'bank', 'rekening', 'dompet', 'tunai', 'reset'],
  ),
  MenuItem(
    id: 'goals',
    title: 'Target Tabungan',
    tile: 'Target',
    subtitle: 'Menabung untuk tujuan, lihat sudah berapa persen',
    group: MenuGroup.uang,
    icon: Icons.flag_rounded,
    color: Color(0xFF8E24AA),
    keywords: ['goal', 'tabungan', 'dana darurat', 'menabung'],
  ),
  MenuItem(
    id: 'budgets',
    title: 'Anggaran Bulanan',
    tile: 'Anggaran',
    subtitle: 'Batasi pengeluaran per kategori setiap bulan',
    group: MenuGroup.uang,
    icon: Icons.pie_chart_rounded,
    color: Color(0xFF00897B),
    keywords: ['budget', 'batas', 'hemat'],
  ),
  MenuItem(
    id: 'recurring',
    title: 'Tagihan & Rutin',
    tile: 'Tagihan',
    subtitle: 'Jadwalkan tagihan, langganan, dan pemasukan tetap',
    group: MenuGroup.uang,
    icon: Icons.event_repeat_rounded,
    color: Color(0xFF5E35B1),
    keywords: ['tagihan', 'rutin', 'langganan', 'listrik', 'gaji', 'jadwal'],
  ),
  MenuItem(
    id: 'gold',
    title: 'Tabungan Emas',
    tile: 'Emas',
    subtitle: 'Catat emas yang kamu punya dan nilainya',
    group: MenuGroup.uang,
    icon: Icons.star_rounded,
    color: Color(0xFFF9A825),
    keywords: ['gram', 'investasi', 'antam'],
  ),
  MenuItem(
    id: 'notifications',
    title: 'Notifikasi',
    tile: 'Notifikasi',
    subtitle: 'Kabar dari grup, pengingat, dan saran',
    group: MenuGroup.pengaturan,
    icon: Icons.notifications_rounded,
    color: Color(0xFFD32F2F),
    keywords: ['pengingat', 'pesan'],
  ),
  MenuItem(
    id: 'sync',
    title: 'Sinkronisasi',
    tile: 'Sinkron',
    subtitle: 'Kirim dan ambil data dari cloud',
    group: MenuGroup.pengaturan,
    icon: Icons.sync_rounded,
    color: Color(0xFF00796B),
    keywords: ['cloud', 'backup', 'cadangan', 'sync'],
  ),
  MenuItem(
    id: 'settings',
    title: 'Pengaturan',
    tile: 'Pengaturan',
    subtitle: 'Profil, kata sandi, cadangan data, hapus akun',
    group: MenuGroup.pengaturan,
    icon: Icons.settings_rounded,
    color: Color(0xFF546E7A),
    keywords: ['profil', 'password', 'sandi', 'akun', 'hapus'],
  ),
];

MenuItem? menuItemById(String id) {
  for (final m in menuItems) {
    if (m.id == id) return m;
  }
  return null;
}

/// The Beranda tiles before the person changes anything.
const defaultFavoriteIds = ['chat', 'manual', 'history', 'accounts', 'goals'];

/// How many favourites fit next to the "Lainnya" tile.
const maxFavorites = 5;

/// Keeps only known ids, once each, at most [maxFavorites]. Falls back to the
/// defaults when nothing valid is left.
List<String> cleanFavorites(Iterable<String>? ids) {
  final out = <String>[];
  for (final id in ids ?? const <String>[]) {
    if (menuItemById(id) != null && !out.contains(id)) out.add(id);
    if (out.length == maxFavorites) break;
  }
  return out.isEmpty ? List.of(defaultFavoriteIds) : out;
}

/// Items matching [query] (title, subtitle and keywords) inside [group].
/// A null [group] means all groups.
List<MenuItem> filterMenuItems({String query = '', MenuGroup? group}) {
  final q = query.trim().toLowerCase();
  return [
    for (final m in menuItems)
      if ((group == null || m.group == group) &&
          (q.isEmpty ||
              m.title.toLowerCase().contains(q) ||
              m.subtitle.toLowerCase().contains(q) ||
              m.keywords.any((k) => k.toLowerCase().contains(q))))
        m,
  ];
}

/// The person's chosen Beranda tiles, shared by Beranda and the Menu page.
class MenuFavorites {
  MenuFavorites._();
  static final MenuFavorites instance = MenuFavorites._();

  static const _prefKey = 'menu_favorites';

  final ValueNotifier<List<String>> ids = ValueNotifier(
    List.of(defaultFavoriteIds),
  );

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    ids.value = cleanFavorites(prefs.getStringList(_prefKey));
  }

  Future<void> save(Iterable<String> chosen) async {
    final clean = cleanFavorites(chosen);
    ids.value = clean;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefKey, clean);
  }
}

import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/core/theme/brand.dart';
import 'package:catatan_keuangan_pintar/services/feature_visibility.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Where an entry sits on the Menu page.
enum MenuGroup { catat, uang, pengaturan }

String menuGroupLabel(MenuGroup g) => switch (g) {
  MenuGroup.catat => tr('Catat', 'Track'),
  MenuGroup.uang => tr('Uang', 'Money'),
  MenuGroup.pengaturan => tr('Pengaturan', 'Settings'),
};

/// One thing the person can open from Beranda tiles or the Menu page.
class MenuItem {
  final String id;

  /// Full name, shown on the Menu page.
  final String title;
  final String? titleEn;

  /// Short name under a Beranda tile.
  final String tile;
  final String? tileEn;

  /// One line saying what is inside, in plain words.
  final String subtitle;
  final String? subtitleEn;
  final MenuGroup group;
  final IconData icon;
  final CoinVloIconKind? customIcon;
  final Color color;

  /// Extra words the search also matches.
  final List<String> keywords;

  const MenuItem({
    required this.id,
    required this.title,
    this.titleEn,
    required this.tile,
    this.tileEn,
    required this.subtitle,
    this.subtitleEn,
    required this.group,
    required this.icon,
    this.customIcon,
    required this.color,
    this.keywords = const [],
  });

  String get localizedTitle => tr(title, titleEn ?? title);
  String get localizedTile => tr(tile, tileEn ?? tile);
  String get localizedSubtitle => tr(subtitle, subtitleEn ?? subtitle);
}

/// The id of the last Beranda tile, which opens the Menu page.
const moreTileId = 'more';

const menuItems = <MenuItem>[
  MenuItem(
    id: 'chat',
    title: 'Catat lewat Chat',
    titleEn: 'AI Chat Log',
    tile: 'Catat Chat',
    tileEn: 'AI Chat',
    subtitle: 'Ketik atau ucapkan, aplikasi yang mencatat',
    subtitleEn: 'Type, speak, or scan receipts naturally',
    group: MenuGroup.catat,
    icon: Icons.chat_bubble_rounded,
    customIcon: CoinVloIconKind.chat,
    color: CoinVloBrand.tileEmerald,
    keywords: ['suara', 'ngobrol', 'struk', 'scan', 'voice', 'receipt'],
  ),
  MenuItem(
    id: 'manual',
    title: 'Catat Manual',
    titleEn: 'Manual Entry',
    tile: 'Catat Manual',
    tileEn: 'Add Entry',
    subtitle: 'Isi sendiri: jumlah, kategori, tanggal',
    subtitleEn: 'Fill in amount, category, account, and date',
    group: MenuGroup.catat,
    icon: Icons.edit_note_rounded,
    customIcon: CoinVloIconKind.manualEdit,
    color: CoinVloBrand.tileOcean,
    keywords: ['formulir', 'input', 'tambah', 'add', 'form'],
  ),
  MenuItem(
    id: 'history',
    title: 'Riwayat Transaksi',
    titleEn: 'Transactions',
    tile: 'Riwayat',
    tileEn: 'History',
    subtitle: 'Lihat, cari, dan ubah catatan yang sudah ada',
    subtitleEn: 'Browse, filter, export, and edit entries',
    group: MenuGroup.catat,
    icon: Icons.receipt_long_rounded,
    customIcon: CoinVloIconKind.history,
    color: CoinVloBrand.tileIndigo,
    keywords: ['transaksi', 'catatan', 'hapus', 'edit', 'export', 'csv', 'pdf'],
  ),
  MenuItem(
    id: 'categories',
    title: 'Kategori',
    titleEn: 'Categories',
    tile: 'Kategori',
    tileEn: 'Categories',
    subtitle: 'Atur kelompok pengeluaran dan pemasukan',
    subtitleEn: 'Organize expense and income groups',
    group: MenuGroup.catat,
    icon: Icons.category_rounded,
    customIcon: CoinVloIconKind.category,
    color: CoinVloBrand.tileAmber,
    keywords: ['kelompok', 'label', 'tags'],
  ),
  MenuItem(
    id: 'accounts',
    title: 'Akun & Dompet',
    titleEn: 'Accounts & Wallets',
    tile: 'Akun',
    tileEn: 'Wallets',
    subtitle: 'Rekening, tunai, dan dompet digital beserta saldonya',
    subtitleEn: 'Bank accounts, cash, e-wallets, and balances',
    group: MenuGroup.uang,
    icon: Icons.account_balance_wallet_rounded,
    customIcon: CoinVloIconKind.wallet,
    color: CoinVloBrand.tileTeal,
    keywords: [
      'saldo',
      'bank',
      'rekening',
      'dompet',
      'tunai',
      'reset',
      'balance',
    ],
  ),
  MenuItem(
    id: 'goals',
    title: 'Target Tabungan',
    titleEn: 'Savings Goals',
    tile: 'Target',
    tileEn: 'Goals',
    subtitle: 'Menabung untuk tujuan, lihat sudah berapa persen',
    subtitleEn: 'Track progress toward your savings targets',
    group: MenuGroup.uang,
    icon: Icons.flag_rounded,
    customIcon: CoinVloIconKind.goal,
    color: CoinVloBrand.tileBerry,
    keywords: ['goal', 'tabungan', 'dana darurat', 'menabung', 'savings'],
  ),
  MenuItem(
    id: 'budgets',
    title: 'Anggaran Bulanan',
    titleEn: 'Monthly Budgets',
    tile: 'Anggaran',
    tileEn: 'Budgets',
    subtitle: 'Batasi pengeluaran per kategori setiap bulan',
    subtitleEn: 'Set monthly spending limits per category',
    group: MenuGroup.uang,
    icon: Icons.pie_chart_rounded,
    customIcon: CoinVloIconKind.budget,
    color: CoinVloBrand.tileGreen,
    keywords: ['budget', 'batas', 'hemat', 'limit'],
  ),
  MenuItem(
    id: 'recurring',
    title: 'Tagihan & Rutin',
    titleEn: 'Bills & Recurring',
    tile: 'Tagihan',
    tileEn: 'Bills',
    subtitle: 'Jadwalkan tagihan, langganan, dan pemasukan tetap',
    subtitleEn: 'Schedule bills, subscriptions, and regular income',
    group: MenuGroup.uang,
    icon: Icons.event_repeat_rounded,
    customIcon: CoinVloIconKind.recurring,
    color: CoinVloBrand.tileViolet,
    keywords: [
      'tagihan',
      'rutin',
      'langganan',
      'listrik',
      'gaji',
      'jadwal',
      'bill',
      'subscription',
    ],
  ),
  MenuItem(
    id: 'gold',
    title: 'Tabungan Emas',
    titleEn: 'Gold Savings',
    tile: 'Emas',
    tileEn: 'Gold',
    subtitle: 'Catat emas yang kamu punya dan nilainya',
    subtitleEn: 'Track your gold holdings and market value',
    group: MenuGroup.uang,
    icon: Icons.star_rounded,
    customIcon: CoinVloIconKind.gold,
    color: CoinVloBrand.tileGold,
    keywords: ['gram', 'investasi', 'antam', 'gold'],
  ),
  MenuItem(
    id: 'notifications',
    title: 'Notifikasi',
    titleEn: 'Notifications',
    tile: 'Notifikasi',
    tileEn: 'Alerts',
    subtitle: 'Kabar dari grup, pengingat, dan saran',
    subtitleEn: 'Group updates, reminders, and smart insights',
    group: MenuGroup.pengaturan,
    icon: Icons.notifications_rounded,
    customIcon: CoinVloIconKind.notifications,
    color: CoinVloBrand.tileCoral,
    keywords: ['pengingat', 'pesan', 'reminder', 'insights'],
  ),
  MenuItem(
    id: 'sync',
    title: 'Sinkronisasi',
    titleEn: 'Cloud Sync',
    tile: 'Sinkron',
    tileEn: 'Sync',
    subtitle: 'Kirim dan ambil data Grup dari cloud',
    subtitleEn: 'Send and fetch your Group data from the cloud',
    group: MenuGroup.pengaturan,
    icon: Icons.sync_rounded,
    customIcon: CoinVloIconKind.sync,
    color: CoinVloBrand.tileOcean,
    keywords: ['cloud', 'backup', 'cadangan', 'sync'],
  ),
  MenuItem(
    id: 'settings',
    title: 'Pengaturan',
    titleEn: 'Settings',
    tile: 'Pengaturan',
    tileEn: 'Settings',
    subtitle: 'Profil, kata sandi, cadangan data, hapus akun',
    subtitleEn: 'Profile, language, currency, backup, security',
    group: MenuGroup.pengaturan,
    icon: Icons.settings_rounded,
    customIcon: CoinVloIconKind.settings,
    color: CoinVloBrand.tileSlate,
    keywords: [
      'profil',
      'password',
      'sandi',
      'akun',
      'hapus',
      'language',
      'currency',
    ],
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
/// A null [group] means all groups. Features the person has switched off are
/// left out unless [includeHidden] is true (used by search, so a hidden
/// feature can still be found and switched on).
List<MenuItem> filterMenuItems({
  String query = '',
  MenuGroup? group,
  bool includeHidden = false,
}) {
  final q = query.trim().toLowerCase();
  final visible = [
    for (final m in menuItems)
      if ((includeHidden || FeatureVisibility.instance.isOn(m.id)) &&
          (group == null || m.group == group))
        m,
  ];
  if (q.isEmpty) return visible;

  final scored = <(int, MenuItem)>[];
  for (final m in visible) {
    final score = _menuMatchScore(m, q);
    if (score != null) scored.add((score, m));
  }
  // Best match first; the catalogue order breaks ties (sort is stable here
  // because the index is part of the key).
  final order = {for (var i = 0; i < menuItems.length; i++) menuItems[i].id: i};
  scored.sort((a, b) {
    final c = a.$1.compareTo(b.$1);
    return c != 0 ? c : order[a.$2.id]!.compareTo(order[b.$2.id]!);
  });
  return [for (final e in scored) e.$2];
}

bool _wordStartsWith(String text, String q) {
  final t = text.toLowerCase();
  var i = t.indexOf(q);
  while (i >= 0) {
    if (i == 0 || !RegExp(r'[a-z0-9]').hasMatch(t[i - 1])) return true;
    i = t.indexOf(q, i + 1);
  }
  return false;
}

/// Lower is better; null means no match. A name or keyword beats a hit in the
/// description, and a description only counts at the start of a word, so
/// "emas" finds Gold and not "pemasukan" (income).
int? _menuMatchScore(MenuItem m, String q) {
  final titles = [m.title, if (m.titleEn != null) m.titleEn!];
  final subtitles = [m.subtitle, if (m.subtitleEn != null) m.subtitleEn!];
  if (titles.any((t) => t.toLowerCase().startsWith(q))) return 0;
  if (titles.any((t) => _wordStartsWith(t, q))) return 1;
  if (m.keywords.any((k) => k.toLowerCase().startsWith(q))) return 2;
  if (titles.any((t) => t.toLowerCase().contains(q))) return 3;
  if (m.keywords.any((k) => k.toLowerCase().contains(q))) return 4;
  if (subtitles.any((t) => _wordStartsWith(t, q))) return 5;
  return null;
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

import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/screens/app_lock_screen.dart';
import 'package:catatan_keuangan_pintar/screens/change_currency_screen.dart';
import 'package:catatan_keuangan_pintar/services/currency_conversion_service.dart';
import 'package:catatan_keuangan_pintar/screens/exchange_rates_screen.dart';
import 'package:catatan_keuangan_pintar/services/app_lock_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_errors.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/backup_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/feature_visibility.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/theme_service.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsScreen extends StatefulWidget {
  final Future<void> Function()? deleteAccountFn;
  final Future<LocalOnlySummary> Function()? localSummaryFn;
  final Future<void> Function(BuildContext)? shareBackupFn;
  final Future<int?> Function()? restoreBackupFn;
  final bool? isLoggedInOverride;

  const SettingsScreen({
    super.key,
    this.deleteAccountFn,
    this.localSummaryFn,
    this.shareBackupFn,
    this.restoreBackupFn,
    this.isLoggedInOverride,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _deleting = false;
  bool _restoring = false;
  bool _voiceAutoSave = true;

  static const _prefVoiceAutoSave = 'voice_auto_save';

  bool get _isLoggedIn =>
      widget.isLoggedInOverride ?? AuthService.instance.isLoggedIn;

  @override
  void initState() {
    super.initState();
    _loadLockSupport();
    _loadUndo();
    _load();
  }

  void _load() {
    if (widget.isLoggedInOverride == null) {
      _nameCtrl.text = AuthService.instance.userName ?? '';
      _emailCtrl.text = AuthService.instance.userEmail ?? '';
    }
    () async {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() {
        _voiceAutoSave = prefs.getBool(_prefVoiceAutoSave) ?? true;
        _loading = false;
      });
    }();
  }

  Future<void> _saveProfile() async {
    if (!AuthService.instance.isLoggedIn) return;
    setState(() => _saving = true);
    try {
      final newName = _nameCtrl.text.trim();
      final newEmail = _emailCtrl.text.trim();

      if (newName.isNotEmpty) {
        await AuthService.instance.updateProfile(fullName: newName);
      }
      if (newEmail.isNotEmpty && newEmail != AuthService.instance.userEmail) {
        await AuthService.instance.updateEmail(newEmail);
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Pengaturan akun berhasil disimpan', 'Account settings saved'),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Gagal menyimpan: $e', 'Could not save: $e')),
          ),
        );
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _pickLanguage() async {
    final selected = await showModalBottomSheet<AppLanguage>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            for (final lang in AppLanguage.values)
              ListTile(
                leading: Icon(
                  LocaleService.instance.choice.value == lang
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(appLanguageLabel(lang)),
                onTap: () => Navigator.of(ctx).pop(lang),
              ),
          ],
        ),
      ),
    );
    if (selected != null) {
      await LocaleService.instance.set(selected);
      if (mounted) setState(() {});
    }
  }

  // ---- App lock ----
  final AppLockService _lock = AppLockService.instance;
  bool _biometricsAvailable = false;

  Future<void> _loadLockSupport() async {
    final ok = await _lock.biometricsAvailable();
    if (mounted) setState(() => _biometricsAvailable = ok);
  }

  Future<void> _toggleLock(bool on) async {
    if (on) {
      final pin = await chooseNewPin(context);
      if (pin == null || !mounted) return;
      var biometrics = false;
      if (_biometricsAvailable) {
        biometrics =
            await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: Text(
                  tr('Pakai sidik jari / wajah?', 'Use fingerprint / face?'),
                ),
                content: Text(
                  tr(
                    'Buka aplikasi lebih cepat tanpa mengetik PIN. PIN tetap dipakai sebagai cadangan.',
                    'Open the app faster without typing the PIN. The PIN stays as a backup.',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.of(ctx).pop(false),
                    child: Text(tr('Tidak', 'No')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    child: Text(tr('Ya', 'Yes')),
                  ),
                ],
              ),
            ) ??
            false;
      }
      await _lock.enable(pin, biometrics: biometrics);
    } else {
      final pin = await confirmCurrentPin(
        context,
        _lock,
        title: tr(
          'Masukkan PIN untuk mematikan kunci',
          'Enter your PIN to turn the lock off',
        ),
      );
      if (pin == null) return;
      await _lock.disable(pin: pin);
    }
    if (mounted) setState(() {});
  }

  Future<void> _changePin() async {
    final old = await confirmCurrentPin(context, _lock);
    if (old == null || !mounted) return;
    final next = await chooseNewPin(context);
    if (next == null) return;
    final ok = await _lock.changePin(old, next);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          ok
              ? tr('PIN diganti.', 'PIN changed.')
              : tr('PIN tidak bisa diganti.', 'The PIN could not be changed.'),
        ),
      ),
    );
  }

  Future<void> _pickLockTimeout() async {
    final options = <int, String>{
      0: tr('Langsung', 'Immediately'),
      60: tr('Setelah 1 menit', 'After 1 minute'),
      300: tr('Setelah 5 menit', 'After 5 minutes'),
    };
    final chosen = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            for (final e in options.entries)
              ListTile(
                leading: Icon(
                  _lock.timeoutSeconds == e.key
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text(e.value),
                onTap: () => Navigator.of(ctx).pop(e.key),
              ),
          ],
        ),
      ),
    );
    if (chosen == null) return;
    await _lock.setTimeoutSeconds(chosen);
    if (mounted) setState(() {});
  }

  String get _lockTimeoutLabel => switch (_lock.timeoutSeconds) {
    0 => tr('Langsung', 'Immediately'),
    60 => tr('Setelah 1 menit', 'After 1 minute'),
    300 => tr('Setelah 5 menit', 'After 5 minutes'),
    final s => '$s s',
  };

  Future<void> _pickCurrency() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const SizedBox(height: 8),
            for (final s in CurrencySpec.supported)
              ListTile(
                leading: Icon(
                  CurrencyService.instance.code == s.code
                      ? Icons.radio_button_checked
                      : Icons.radio_button_off,
                ),
                title: Text('${s.code} (${s.symbol.trim()})'),
                subtitle: Text(s.name),
                onTap: () => Navigator.of(ctx).pop(s.code),
              ),
          ],
        ),
      ),
    );
    if (selected == null || selected == CurrencyService.instance.code) return;
    if (!mounted) return;
    // With nothing recorded yet there is nothing to convert: just switch.
    final from = CurrencyService.instance.code;
    final p = await CurrencyConversionService.instance.preview(1, selected);
    if (p.isEmpty) {
      await CurrencyService.instance.setCurrency(selected);
      if (mounted) setState(() {});
      return;
    }
    if (!mounted) return;
    final changed = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => ChangeCurrencyScreen(to: selected)),
    );
    if (changed != true) return;
    await _loadUndo();
    if (!mounted) return;
    setState(() {});
    if (_undo != null && _undo!.from == from) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Semua nominal sudah dikonversi ke $selected.',
              'Every amount is now converted to $selected.',
            ),
          ),
          action: SnackBarAction(
            label: tr('Urungkan', 'Undo'),
            onPressed: _undoConversion,
          ),
        ),
      );
    }
  }

  ConversionRecord? _undo;

  Future<void> _loadUndo() async {
    final u = await CurrencyConversionService.instance.pendingUndo();
    if (mounted) setState(() => _undo = u);
  }

  Future<void> _undoConversion() async {
    final u = _undo;
    if (u == null) return;
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Urungkan konversi?', 'Undo the conversion?')),
        content: Text(
          tr(
            'Semua nominal kembali ke ${u.from} seperti sebelum dikonversi. Catatan yang dibuat sesudahnya ikut diubah kembali.',
            'Every amount goes back to ${u.from} as it was before. Entries made since are converted back too.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Batal', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Urungkan', 'Undo')),
          ),
        ],
      ),
    );
    if (go != true) return;
    await CurrencyConversionService.instance.undo();
    await _loadUndo();
    if (mounted) setState(() {});
  }

  // Same code flow as "Lupa password", with the email already filled in.
  void _resetPassword() {
    final email = AuthService.instance.userEmail;
    if (email == null || email.isEmpty) return;
    context.push('/forgot-password', extra: email);
  }

  Future<void> _toggleVoiceAutoSave(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefVoiceAutoSave, value);
    setState(() => _voiceAutoSave = value);
  }

  void _showAppGuide(BuildContext context) {
    FeatureGuideSheet.show(
      context: context,
      title: tr('Panduan Aplikasi', 'App guide'),
      steps: [
        GuideStep(
          title: tr('Beranda', 'Home'),
          description: tr(
            'Lihat ringkasan keuanganmu: pemasukan, pengeluaran, saldo, dan grafik.',
            'See your money at a glance: income, spending, balance and charts.',
          ),
          customIcon: CoinVloIconKind.home,
        ),
        GuideStep(
          title: tr('Chat', 'Chat'),
          description: tr(
            'Catat dengan kalimat biasa, contoh: "beli nasi goreng 25rb" atau "gaji 5 juta".',
            'Record with plain sentences, e.g. "lunch 15" or "salary 3000".',
          ),
          customIcon: CoinVloIconKind.chat,
        ),
        GuideStep(
          title: tr('Input manual', 'Manual entry'),
          description: tr(
            'Pakai form lengkap untuk mengisi kategori, akun, dan tanggal.',
            'Use the full form to set category, account and date.',
          ),
          customIcon: CoinVloIconKind.manualEdit,
        ),
        GuideStep(
          title: tr('Target Tabungan', 'Savings goals'),
          description: tr(
            'Buat dan pantau target tabungan seperti Haji, Rumah, atau dana darurat.',
            'Create and track savings goals such as a house, a trip or an emergency fund.',
          ),
          customIcon: CoinVloIconKind.goal,
        ),
        GuideStep(
          title: tr('Akun & Dompet', 'Accounts & wallets'),
          description: tr(
            'Kelola akun: Bank, Tunai, Dompet Digital, Kartu Kredit, dan lihat saldo tiap akun.',
            'Manage accounts: bank, cash, e-wallet, credit card, and see each balance.',
          ),
          customIcon: CoinVloIconKind.wallet,
        ),
        GuideStep(
          title: tr('Kategori', 'Categories'),
          description: tr(
            'Atur kategori pemasukan dan pengeluaran sesuai kebutuhanmu.',
            'Set up income and expense categories the way you like.',
          ),
          customIcon: CoinVloIconKind.category,
        ),
        GuideStep(
          title: tr('Scan struk', 'Scan receipts'),
          description: tr(
            'Foto struk belanja, lalu CoinVlo membaca isinya untukmu.',
            'Photograph a receipt and CoinVlo reads it for you.',
          ),
          customIcon: CoinVloIconKind.scan,
        ),
        GuideStep(
          title: tr('Suara', 'Voice'),
          description: tr(
            'Ucapkan transaksimu, tanpa perlu mengetik.',
            'Say your transaction out loud, no typing needed.',
          ),
          customIcon: CoinVloIconKind.mic,
        ),
        GuideStep(
          title: tr('Pengingat & wawasan', 'Reminders & insights'),
          description: tr(
            'Dapat pola pengeluaran, tips hemat, dan pengingat untuk targetmu.',
            'Get spending patterns, saving tips and reminders for your goals.',
          ),
          customIcon: CoinVloIconKind.notifications,
        ),
        GuideStep(
          title: tr('Grup bersama', 'Shared groups'),
          description: tr(
            'Buat grup untuk keluarga atau pasangan, lalu catat dan pantau bersama. Catatan pribadimu tetap di HP ini.',
            'Create a group for family or a partner and track together. Your personal records stay on this phone.',
          ),
          customIcon: CoinVloIconKind.group,
        ),
      ],
    );
  }

  Future<void> _resetTutorials() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Reset Tutorial', 'Reset tutorial')),
        content: Text(
          tr(
            'Apakah Anda yakin ingin menampilkan kembali semua tutorial?',
            'Show all tutorials again?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Batal', 'Cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );

    if (confirm == true) {
      await TutorialService.instance.resetAllTutorials();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Tutorial berhasil direset. Buka fitur untuk melihat tutorial kembali.',
                'Tutorials reset. Open a feature to see its tutorial again.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> _startInteractiveTutorialNow() async {
    await TutorialService.instance.requestInteractiveAppTour();
    if (!mounted) return;
    context.pop(true);
  }

  Future<void> _exportBackup() async {
    try {
      await (widget.shareBackupFn ?? BackupService.instance.shareBackup).call(
        context,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Gagal membuat cadangan: $e', 'Could not create backup: $e'),
          ),
        ),
      );
    }
  }

  Future<void> _restoreBackup() async {
    if (_restoring) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Pulihkan cadangan JSON?', 'Restore JSON backup?')),
        content: Text(
          tr(
            'Data dari file cadangan akan digabungkan ke perangkat ini. Baris dengan ID yang sama akan diperbarui.',
            'Data from the backup file will be merged into this device. Rows with the same ID will be updated.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Batal', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Pilih file', 'Choose file')),
          ),
        ],
      ),
    );
    if (confirm != true || !mounted) return;

    setState(() => _restoring = true);
    try {
      final restored =
          await (widget.restoreBackupFn ??
                  BackupService.instance.pickAndRestoreBackup)
              .call();
      if (!mounted || restored == null) return;
      await FeatureVisibility.instance.enableAll();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              '$restored baris data berhasil dipulihkan dari cadangan',
              '$restored rows restored from the backup',
            ),
          ),
        ),
      );
    } on FormatException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Gagal memulihkan cadangan: $e', 'Could not restore backup: $e'),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _confirmAndDeleteAccount() async {
    if (_deleting || !_isLoggedIn) return;
    final summary =
        await (widget.localSummaryFn ?? BackupService.instance.localOnlySummary)
            .call();
    if (!mounted) return;

    String? backupNote;
    var confirmed = false;
    while (mounted) {
      if (!mounted) return;
      final choice = await showDialog<String>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          final cs = Theme.of(ctx).colorScheme;
          return AlertDialog(
            icon: Icon(
              Icons.delete_forever_outlined,
              color: cs.error,
              size: 32,
            ),
            title: Text(
              tr('Hapus akun permanen?', 'Delete account permanently?'),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(
                    'Akun, profil, data pribadi, dan keanggotaan grupmu akan '
                        'dihapus permanen dari server dan perangkat ini. Tindakan ini '
                        'tidak dapat dibatalkan.',
                    'Your account, profile, personal data and group memberships '
                        'will be permanently deleted from the server and this device. '
                        'This cannot be undone.',
                  ),
                ),
                if (!summary.isEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    'Di HP ini masih ada ${summary.describe()} yang tidak '
                    'tersimpan di cloud.',
                  ),
                ],
                if (backupNote != null) ...[
                  const SizedBox(height: 12),
                  Text(backupNote, style: TextStyle(color: cs.primary)),
                ],
              ],
            ),
            actionsOverflowDirection: VerticalDirection.down,
            actions: [
              if (!summary.isEmpty)
                FilledButton.tonalIcon(
                  onPressed: () => Navigator.pop(ctx, 'backup'),
                  icon: const CoinVloIcon(
                    CoinVloIconKind.share,
                    inheritColor: true,
                  ),
                  label: Text(
                    tr('Simpan cadangan dulu', 'Save a backup first'),
                  ),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'cancel'),
                child: Text(tr('Batal', 'Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, 'delete'),
                style: FilledButton.styleFrom(
                  backgroundColor: cs.error,
                  foregroundColor: cs.onError,
                ),
                child: Text(
                  tr('Hapus akun permanen', 'Delete account permanently'),
                ),
              ),
            ],
          );
        },
      );

      if (choice == 'delete') {
        confirmed = true;
        break;
      }
      if (choice != 'backup' || !mounted) return;

      try {
        await (widget.shareBackupFn ?? BackupService.instance.shareBackup).call(
          context,
        );
        backupNote = tr(
          'Cadangan dibagikan. Pastikan file sudah tersimpan sebelum menghapus akun.',
          'Backup shared. Make sure the file is saved before deleting your account.',
        );
      } catch (e) {
        backupNote = tr(
          'Gagal membuat cadangan: $e',
          'Could not create backup: $e',
        );
      }
    }

    if (!confirmed || !mounted) return;
    setState(() => _deleting = true);
    try {
      await (widget.deleteAccountFn ?? AuthService.instance.deleteAccount)
          .call();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Akun berhasil dihapus permanen', 'Account deleted permanently'),
          ),
        ),
      );
      context.go('/login');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Gagal menghapus akun: ${friendlyAuthError(e)}',
              'Could not delete account: ${friendlyAuthError(e)}',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;

    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Pengaturan', 'Settings'))),
        body: ListView(
          padding: const EdgeInsets.all(16),
          physics: const NeverScrollableScrollPhysics(),
          children: const [
            Skeleton(height: 200),
            SizedBox(height: 12),
            Skeleton(height: 120),
          ],
        ),
      );
    }

    Widget section(String title, List<Widget> children) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(left: 4, bottom: 8),
              child: Text(
                title,
                style: tt.labelLarge?.copyWith(
                  color: cs.onSurfaceVariant,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(children: children),
            ),
          ],
        ),
      );
    }

    Widget actionTile({
      IconData? icon,
      CoinVloIconKind? customIcon,
      required Color color,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) {
      return ListTile(
        leading: customIcon != null
            ? CoinVloBadge(customIcon, color: color, size: 40)
            : IconBadge(icon ?? Icons.settings, color: color, size: 40),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: Icon(Icons.chevron_right, color: cs.outline),
        onTap: onTap,
      );
    }

    return Scaffold(
      appBar: AppBar(title: Text(tr('Pengaturan', 'Settings'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_isLoggedIn)
                section(tr('Akun', 'Account'), [
                  ListTile(
                    leading: CoinVloBadge(
                      CoinVloIconKind.person,
                      color: cs.primary,
                      size: 40,
                    ),
                    title: Text(tr('Mode tamu', 'Guest mode')),
                    subtitle: Text(
                      tr(
                        'Catatan pribadimu tetap di HP ini. Masuk untuk mengubah nama atau email dan memakai Grup.',
                        'Your personal records stay on this phone. Sign in to change your name or email and to use Groups.',
                      ),
                    ),
                    trailing: Icon(Icons.chevron_right, color: cs.outline),
                    onTap: () => context.go('/login'),
                  ),
                ])
              else
                section(tr('Profil', 'Profile'), [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      children: [
                        TextField(
                          controller: _nameCtrl,
                          textCapitalization: TextCapitalization.words,
                          decoration: InputDecoration(
                            labelText: tr('Nama lengkap', 'Full name'),
                            prefixIcon: const CoinVloIcon(
                              CoinVloIconKind.person,
                              inheritColor: true,
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'Email',
                            prefixIcon: Icon(Icons.email_outlined),
                          ),
                        ),
                        const SizedBox(height: 16),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _saving ? null : _saveProfile,
                            child: Text(
                              _saving
                                  ? tr('Menyimpan...', 'Saving...')
                                  : tr('Simpan perubahan', 'Save changes'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ]),
              section(tr('Tampilan & Bahasa', 'Display & Language'), [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: ValueListenableBuilder<ThemeMode>(
                    valueListenable: ThemeService.instance.mode,
                    builder: (context, mode, _) => Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('Tema', 'Theme'),
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          mode == ThemeMode.system
                              ? tr(
                                  'Mengikuti pengaturan HP kamu',
                                  'Follows your device theme',
                                )
                              : '${tr('Selalu', 'Always')} ${themeModeLabel(mode).toLowerCase()}',
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                        const SizedBox(height: 12),
                        SizedBox(
                          width: double.infinity,
                          child: SegmentedButton<ThemeMode>(
                            showSelectedIcon: false,
                            segments: [
                              ButtonSegment(
                                value: ThemeMode.system,
                                icon: const Icon(Icons.brightness_auto_rounded),
                                label: Text(tr('Otomatis', 'Auto')),
                              ),
                              ButtonSegment(
                                value: ThemeMode.light,
                                icon: const Icon(Icons.light_mode_rounded),
                                label: Text(tr('Terang', 'Light')),
                              ),
                              ButtonSegment(
                                value: ThemeMode.dark,
                                icon: const Icon(Icons.dark_mode_rounded),
                                label: Text(tr('Gelap', 'Dark')),
                              ),
                            ],
                            selected: {mode},
                            onSelectionChanged: (s) =>
                                ThemeService.instance.set(s.first),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Divider(height: 1),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: ListenableBuilder(
                    listenable: Listenable.merge([
                      LocaleService.instance.choice,
                      CurrencyService.instance.spec,
                    ]),
                    builder: (context, _) {
                      final lang = LocaleService.instance.choice.value;
                      final curr = CurrencyService.instance.spec.value;
                      final langText = lang == AppLanguage.system
                          ? tr('Bahasa: Auto', 'Lang: Auto')
                          : appLanguageLabel(lang);
                      return Row(
                        children: [
                          Expanded(
                            child: FilterPill(
                              icon: Icons.translate_rounded,
                              label: langText,
                              onTap: _pickLanguage,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilterPill(
                              icon: Icons.payments_outlined,
                              label: '${curr.code} (${curr.symbol.trim()})',
                              onTap: _pickCurrency,
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ]),
              section(tr('Preferensi', 'Preferences'), [
                SwitchListTile(
                  secondary: CoinVloBadge(
                    CoinVloIconKind.mic,
                    color: f.saving,
                    size: 40,
                  ),
                  title: Text(tr('Simpan suara otomatis', 'Auto-save voice')),
                  subtitle: Text(
                    tr(
                      'Simpan otomatis jika tidak ada konfirmasi 5 detik',
                      'Save automatically after 5 seconds without confirmation',
                    ),
                  ),
                  value: _voiceAutoSave,
                  onChanged: _toggleVoiceAutoSave,
                ),
                if (_undo != null)
                  actionTile(
                    icon: Icons.undo_rounded,
                    color: f.expense,
                    title: tr(
                      'Urungkan konversi ke ${_undo!.to}',
                      'Undo the conversion to ${_undo!.to}',
                    ),
                    subtitle: tr(
                      'Kembali ke ${_undo!.from}, tersedia 7 hari',
                      'Back to ${_undo!.from}, available for 7 days',
                    ),
                    onTap: _undoConversion,
                  ),
                actionTile(
                  icon: Icons.currency_exchange_rounded,
                  color: f.income,
                  title: tr('Kurs mata uang', 'Exchange rates'),
                  subtitle: tr(
                    'Untuk catatan dalam USD, EUR, SGD dan lainnya',
                    'For entries in USD, EUR, SGD and others',
                  ),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => const ExchangeRatesScreen(),
                    ),
                  ),
                ),
              ]),
              section(tr('Keamanan', 'Security'), [
                SwitchListTile(
                  secondary: IconBadge(
                    Icons.lock_outline_rounded,
                    color: f.saving,
                    size: 40,
                  ),
                  title: Text(tr('Kunci aplikasi', 'App lock')),
                  subtitle: Text(
                    tr(
                      'Minta PIN setiap membuka CoinVlo',
                      'Ask for a PIN every time CoinVlo opens',
                    ),
                  ),
                  value: _lock.enabled,
                  onChanged: _toggleLock,
                ),
                if (_lock.enabled) ...[
                  if (_biometricsAvailable)
                    SwitchListTile(
                      title: Text(
                        tr('Sidik jari / wajah', 'Fingerprint / face'),
                      ),
                      value: _lock.useBiometrics,
                      onChanged: (v) async {
                        await _lock.setBiometrics(v);
                        if (mounted) setState(() {});
                      },
                    ),
                  ListTile(
                    title: Text(tr('Kunci setelah', 'Lock after')),
                    subtitle: Text(_lockTimeoutLabel),
                    trailing: Icon(Icons.chevron_right, color: cs.outline),
                    onTap: _pickLockTimeout,
                  ),
                  ListTile(
                    title: Text(tr('Ganti PIN', 'Change PIN')),
                    trailing: Icon(Icons.chevron_right, color: cs.outline),
                    onTap: _changePin,
                  ),
                ],
              ]),
              section(tr('Bantuan & tutorial', 'Help & tutorial'), [
                actionTile(
                  customIcon: CoinVloIconKind.assistant,
                  color: f.saving,
                  title: tr('Panduan aplikasi', 'App guide'),
                  subtitle: tr(
                    'Lihat panduan lengkap fitur aplikasi',
                    'Read the complete feature walkthrough',
                  ),
                  onTap: () => _showAppGuide(context),
                ),
                actionTile(
                  customIcon: CoinVloIconKind.sparkles,
                  color: f.income,
                  title: tr(
                    'Mulai tutorial interaktif',
                    'Start interactive tour',
                  ),
                  subtitle: tr(
                    'Jalankan tur panduan fitur dari beranda',
                    'Launch the guided tour from the home screen',
                  ),
                  onTap: _startInteractiveTutorialNow,
                ),
                actionTile(
                  customIcon: CoinVloIconKind.sync,
                  color: f.gold,
                  title: tr('Reset tutorial', 'Reset tutorials'),
                  subtitle: tr(
                    'Tampilkan kembali tutorial untuk pengguna baru',
                    'Show first-time tutorials again',
                  ),
                  onTap: _resetTutorials,
                ),
              ]),
              section(tr('Cadangan data', 'Data backup'), [
                actionTile(
                  customIcon: CoinVloIconKind.share,
                  color: f.income,
                  title: tr('Simpan cadangan (JSON)', 'Export backup (JSON)'),
                  subtitle: tr(
                    'Ekspor seluruh datamu ke file untuk disimpan',
                    'Export all your data to a backup file',
                  ),
                  onTap: _exportBackup,
                ),
                actionTile(
                  customIcon: CoinVloIconKind.csv,
                  color: f.saving,
                  title: _restoring
                      ? tr('Memulihkan cadangan...', 'Restoring backup...')
                      : tr('Pulihkan dari cadangan', 'Restore from backup'),
                  subtitle: tr(
                    'Impor file cadangan JSON ke perangkat ini',
                    'Import a JSON backup file onto this device',
                  ),
                  onTap: _restoring ? () {} : _restoreBackup,
                ),
              ]),
              if (_isLoggedIn)
                section(tr('Keamanan', 'Security'), [
                  actionTile(
                    customIcon: CoinVloIconKind.shield,
                    color: f.investment,
                    title: tr('Reset password', 'Reset password'),
                    subtitle: tr(
                      'Kami kirim kode verifikasi ke emailmu',
                      'We will send a verification code to your email',
                    ),
                    onTap: _resetPassword,
                  ),
                  actionTile(
                    customIcon: CoinVloIconKind.trash,
                    color: cs.error,
                    title: _deleting
                        ? tr('Menghapus akun...', 'Deleting account...')
                        : tr('Hapus akun', 'Delete account'),
                    subtitle: tr(
                      'Hapus akun dan seluruh datamu secara permanen',
                      'Permanently delete your account and all data',
                    ),
                    onTap: _deleting ? () {} : _confirmAndDeleteAccount,
                  ),
                ]),
            ],
          ),
        ],
      ),
    );
  }
}

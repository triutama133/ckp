import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _voiceAutoSave = true;

  static const _prefVoiceAutoSave = 'voice_auto_save';

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    final name = AuthService.instance.userName ?? '';
    final email = AuthService.instance.userEmail ?? '';
    _nameCtrl.text = name;
    _emailCtrl.text = email;
    () async {
      final prefs = await SharedPreferences.getInstance();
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
          const SnackBar(content: Text('Pengaturan akun berhasil disimpan')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal menyimpan: $e')));
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  Future<void> _resetPassword() async {
    final email = AuthService.instance.userEmail;
    if (email == null || email.isEmpty) return;
    try {
      await AuthService.instance.resetPassword(email);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Email reset password dikirim')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal mengirim reset: $e')));
      }
    }
  }

  Future<void> _toggleVoiceAutoSave(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_prefVoiceAutoSave, value);
    setState(() => _voiceAutoSave = value);
  }

  void _showAppGuide(BuildContext context) {
    FeatureGuideSheet.show(
      context: context,
      title: 'Panduan Aplikasi',
      steps: [
        const GuideStep(
          title: 'Dashboard',
          description:
              'Lihat ringkasan keuangan Anda: pemasukan, pengeluaran, saldo, dan grafik analisis.',
          icon: Icons.dashboard,
        ),
        const GuideStep(
          title: 'Chat Input',
          description:
              'Input transaksi dengan bahasa natural, contoh: "beli nasi goreng 25rb" atau "gaji bulan ini 5 juta".',
          icon: Icons.chat,
        ),
        const GuideStep(
          title: 'Input Manual',
          description:
              'Gunakan form lengkap untuk memasukkan transaksi dengan detail kategori, akun, dan target.',
          icon: Icons.edit,
        ),
        const GuideStep(
          title: 'Target & Goals',
          description:
              'Buat dan kelola target tabungan seperti Haji, Umroh, Rumah, atau investasi lainnya.',
          icon: Icons.flag,
        ),
        const GuideStep(
          title: 'Akun & Sumber Dana',
          description:
              'Kelola berbagai akun: Bank, Tunai, Dompet Digital, Kartu Kredit. Track saldo setiap akun.',
          icon: Icons.account_balance_wallet,
        ),
        const GuideStep(
          title: 'Kategori',
          description:
              'Atur kategori pemasukan dan pengeluaran. Bisa dibuat otomatis atau custom sesuai kebutuhan.',
          icon: Icons.category,
        ),
        const GuideStep(
          title: 'Scan Struk',
          description:
              'Gunakan kamera untuk scan struk belanja. Aplikasi akan ekstrak informasi secara otomatis.',
          icon: Icons.camera_alt,
        ),
        const GuideStep(
          title: 'Voice Input',
          description:
              'Gunakan suara untuk input transaksi dengan cepat, tanpa perlu mengetik.',
          icon: Icons.mic,
        ),
        const GuideStep(
          title: 'Notifikasi & Insights',
          description:
              'Dapatkan analisis pola pengeluaran, tips menabung, dan reminder untuk goal Anda.',
          icon: Icons.notifications,
        ),
        const GuideStep(
          title: 'Kolaborasi Grup',
          description:
              'Buat grup keuangan keluarga atau tim untuk berbagi transaksi dan target bersama.',
          icon: Icons.group,
        ),
      ],
    );
  }

  Future<void> _resetTutorials() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Reset Tutorial'),
        content: const Text(
          'Apakah Anda yakin ingin menampilkan kembali semua tutorial?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Batal'),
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
          const SnackBar(
            content: Text(
              'Tutorial berhasil direset. Buka fitur untuk melihat tutorial kembali.',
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
        appBar: AppBar(title: const Text('Pengaturan')),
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

    if (!AuthService.instance.isLoggedIn) {
      return Scaffold(
        appBar: AppBar(title: const Text('Pengaturan')),
        body: EmptyState(
          icon: Icons.person_outline,
          title: 'Mode tamu',
          message:
              'Login untuk mengubah nama atau email dan menyinkronkan data.',
          actionLabel: 'Login / Daftar',
          onAction: () => context.go('/login'),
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
      required IconData icon,
      required Color color,
      required String title,
      required String subtitle,
      required VoidCallback onTap,
    }) {
      return ListTile(
        leading: IconBadge(icon, color: color, size: 40),
        title: Text(title),
        subtitle: Text(subtitle),
        trailing: Icon(Icons.chevron_right, color: cs.outline),
        onTap: onTap,
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          section('Profil', [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  TextField(
                    controller: _nameCtrl,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Nama lengkap',
                      prefixIcon: Icon(Icons.person_outline),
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
                        _saving ? 'Menyimpan...' : 'Simpan perubahan',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ]),
          section('Preferensi', [
            SwitchListTile(
              secondary: IconBadge(Icons.mic_none, color: f.saving, size: 40),
              title: const Text('Auto-save voice'),
              subtitle: const Text(
                'Simpan otomatis jika tidak ada konfirmasi 5 detik',
              ),
              value: _voiceAutoSave,
              onChanged: _toggleVoiceAutoSave,
            ),
          ]),
          section('Bantuan & tutorial', [
            actionTile(
              icon: Icons.help_outline,
              color: f.saving,
              title: 'Panduan aplikasi',
              subtitle: 'Lihat panduan lengkap fitur aplikasi',
              onTap: () => _showAppGuide(context),
            ),
            actionTile(
              icon: Icons.play_circle_outline,
              color: f.income,
              title: 'Mulai tutorial interaktif',
              subtitle: 'Jalankan tur panduan fitur dari beranda',
              onTap: _startInteractiveTutorialNow,
            ),
            actionTile(
              icon: Icons.refresh,
              color: f.gold,
              title: 'Reset tutorial',
              subtitle: 'Tampilkan kembali tutorial untuk pengguna baru',
              onTap: _resetTutorials,
            ),
          ]),
          section('Keamanan', [
            actionTile(
              icon: Icons.lock_reset,
              color: f.investment,
              title: 'Reset password',
              subtitle: 'Kami akan kirim email reset password',
              onTap: _resetPassword,
            ),
          ]),
        ],
      ),
    );
  }
}

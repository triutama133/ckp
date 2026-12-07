import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/backup_service.dart';

/// Logging out clears the phone's database, and personal entries are never
/// uploaded, so they would be gone for good. Tells the user how much that is
/// and offers a backup first. Returns true when it is fine to log out.
Future<bool> confirmLogoutDataLoss(BuildContext context) async {
  final summary = await BackupService.instance.localOnlySummary();
  if (summary.isEmpty || !context.mounted) return true;

  String? note;
  while (context.mounted) {
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: cs.error, size: 32),
          title: const Text('Data pribadi akan terhapus'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${summary.describe()} hanya ada di HP ini. Data Pribadi '
                'tidak diunggah ke cloud, jadi logout akan menghapusnya '
                'selamanya.',
              ),
              const SizedBox(height: 12),
              const Text('Simpan cadangan dulu agar datamu tetap ada di file.'),
              if (note != null) ...[
                const SizedBox(height: 12),
                Text(note, style: TextStyle(color: cs.primary)),
              ],
            ],
          ),
          actionsOverflowDirection: VerticalDirection.down,
          actions: [
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, 'backup'),
              icon: const Icon(Icons.ios_share),
              label: const Text('Simpan cadangan'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('Batal'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'logout'),
              style: TextButton.styleFrom(foregroundColor: cs.error),
              child: const Text('Hapus & logout'),
            ),
          ],
        );
      },
    );

    if (choice == 'logout') return true;
    if (choice != 'backup') return false;

    try {
      await BackupService.instance.shareBackup(context);
      note =
          'Cadangan dibagikan. Pastikan file sudah tersimpan sebelum logout.';
    } catch (e) {
      note = 'Gagal membuat cadangan: $e';
    }
  }
  return false;
}

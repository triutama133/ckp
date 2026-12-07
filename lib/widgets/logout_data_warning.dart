import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/backup_service.dart';

enum LogoutDataChoice { keep, discard, cancel }

/// Personal entries are never uploaded and logging out clears the phone's
/// database. Asks whether to keep them on this phone (they come back at the
/// next login) or delete them. With nothing personal there is nothing to ask.
Future<LogoutDataChoice> askLogoutDataChoice(BuildContext context) async {
  final summary = await BackupService.instance.localOnlySummary();
  if (summary.isEmpty || !context.mounted) return LogoutDataChoice.discard;

  String? note;
  while (context.mounted) {
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          icon: Icon(Icons.lock_person_outlined, color: cs.primary, size: 32),
          title: const Text('Simpan data pribadi?'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${summary.describe()} hanya ada di HP ini. Data Pribadi '
                'tidak diunggah ke cloud.',
              ),
              const SizedBox(height: 12),
              const Text(
                'Simpan: data tetap di HP ini dan kembali otomatis saat kamu '
                'login lagi dengan akun ini. Data hilang jika aplikasi '
                'dihapus.',
              ),
              const SizedBox(height: 8),
              Text(
                'Hapus: data pribadi hilang selamanya.',
                style: TextStyle(color: cs.error),
              ),
              if (note != null) ...[
                const SizedBox(height: 12),
                Text(note, style: TextStyle(color: cs.primary)),
              ],
            ],
          ),
          actionsOverflowDirection: VerticalDirection.down,
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'keep'),
              child: const Text('Simpan & logout'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              style: TextButton.styleFrom(foregroundColor: cs.error),
              child: const Text('Hapus data & logout'),
            ),
            TextButton.icon(
              onPressed: () => Navigator.pop(ctx, 'share'),
              icon: const Icon(Icons.ios_share, size: 18),
              label: const Text('Kirim file cadangan'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: const Text('Batal'),
            ),
          ],
        );
      },
    );

    switch (choice) {
      case 'keep':
        return LogoutDataChoice.keep;
      case 'discard':
        return LogoutDataChoice.discard;
      case 'share':
        try {
          await BackupService.instance.shareBackup(context);
          note = 'File cadangan dibagikan.';
        } catch (e) {
          note = 'Gagal membuat file cadangan: $e';
        }
      default:
        return LogoutDataChoice.cancel;
    }
  }
  return LogoutDataChoice.cancel;
}

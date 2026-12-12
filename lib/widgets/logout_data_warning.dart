import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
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
    if (!context.mounted) return LogoutDataChoice.keep;
    final choice = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          icon: Icon(Icons.lock_person_outlined, color: cs.primary, size: 32),
          title: Text(tr('Simpan data pribadi?', 'Keep your personal data?')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                tr(
                  '${summary.describe()} hanya ada di HP ini. Data Pribadi tidak diunggah ke cloud.',
                  '${summary.describe()} exists only on this phone. Personal data is never uploaded to the cloud.',
                ),
              ),
              const SizedBox(height: 12),
              Text(
                tr(
                  'Simpan: data tetap di HP ini dan kembali otomatis saat kamu '
                      'login lagi dengan akun ini. Data hilang jika aplikasi '
                      'dihapus.',
                  'Keep: your data stays on this phone and comes back '
                      'automatically when you sign in again with this account. '
                      'It is lost if the app is deleted.',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                tr(
                  'Hapus: data pribadi hilang selamanya.',
                  'Delete: your personal data is gone for good.',
                ),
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
              child: Text(tr('Simpan & logout', 'Keep & log out')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'discard'),
              style: TextButton.styleFrom(foregroundColor: cs.error),
              child: Text(tr('Hapus data & logout', 'Delete data & log out')),
            ),
            TextButton.icon(
              onPressed: () => Navigator.pop(ctx, 'share'),
              icon: const CoinVloIcon(
                CoinVloIconKind.share,
                size: 18,
                inheritColor: true,
              ),
              label: Text(tr('Kirim file cadangan', 'Send backup file')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'cancel'),
              child: Text(tr('Batal', 'Cancel')),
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
        if (!context.mounted) return LogoutDataChoice.keep;
        try {
          await BackupService.instance.shareBackup(context);
          note = 'File cadangan dibagikan.';
        } catch (e) {
          note = tr(
            'Gagal membuat file cadangan: $e',
            'Could not create backup file: $e',
          );
        }
      default:
        return LogoutDataChoice.cancel;
    }
  }
  return LogoutDataChoice.cancel;
}

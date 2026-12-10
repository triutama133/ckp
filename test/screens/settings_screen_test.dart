import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/screens/settings_screen.dart';
import 'package:catatan_keuangan_pintar/services/backup_service.dart';

Widget _host({
  required Future<void> Function() onDelete,
  LocalOnlySummary summary = const LocalOnlySummary(),
  Future<void> Function(BuildContext)? onBackup,
  Future<int?> Function()? onRestore,
}) {
  final router = GoRouter(
    initialLocation: '/settings',
    routes: [
      GoRoute(
        path: '/login',
        builder: (_, _) => const Scaffold(body: Text('LOGIN PAGE')),
      ),
      GoRoute(
        path: '/settings',
        builder: (_, _) => SettingsScreen(
          isLoggedInOverride: true,
          deleteAccountFn: onDelete,
          localSummaryFn: () async => summary,
          shareBackupFn: onBackup,
          restoreBackupFn: onRestore,
        ),
      ),
    ],
  );
  return MaterialApp.router(routerConfig: router, theme: AppTheme.lightTheme);
}

Future<void> _openTile(WidgetTester tester, String label) async {
  await tester.pumpAndSettle();
  await tester.drag(find.byType(ListView), const Offset(0, -600));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Future<void> _openDeleteDialog(WidgetTester tester) =>
    _openTile(tester, 'Hapus akun');

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('SettingsScreen as a guest', () {
    testWidgets(
      'still offers language, currency and backup, but no account deletion',
      (tester) async {
        final router = GoRouter(
          initialLocation: '/settings',
          routes: [
            GoRoute(
              path: '/login',
              builder: (_, _) => const Scaffold(body: Text('LOGIN PAGE')),
            ),
            GoRoute(
              path: '/settings',
              builder: (_, _) =>
                  const SettingsScreen(isLoggedInOverride: false),
            ),
          ],
        );
        await tester.pumpWidget(
          MaterialApp.router(routerConfig: router, theme: AppTheme.lightTheme),
        );
        await tester.pumpAndSettle();

        expect(find.text('Mode tamu'), findsOneWidget);
        expect(find.text('Tema'), findsOneWidget);
        expect(find.text('Cadangan data'), findsWidgets);
        expect(find.text('Hapus akun'), findsNothing);

        await tester.tap(find.text('Mode tamu'));
        await tester.pumpAndSettle();
        expect(find.text('LOGIN PAGE'), findsOneWidget);
      },
    );
  });

  group('SettingsScreen delete account', () {
    testWidgets('canceling confirmation keeps user on settings', (
      tester,
    ) async {
      var deleted = 0;
      await tester.pumpWidget(_host(onDelete: () async => deleted++));
      await _openDeleteDialog(tester);

      expect(find.text('Hapus akun permanen?'), findsOneWidget);
      await tester.tap(find.text('Batal'));
      await tester.pumpAndSettle();

      expect(deleted, 0);
      expect(find.text('Pengaturan'), findsOneWidget);
    });

    testWidgets('confirming deletes account and navigates to login', (
      tester,
    ) async {
      var deleted = 0;
      await tester.pumpWidget(_host(onDelete: () async => deleted++));
      await _openDeleteDialog(tester);

      await tester.tap(find.text('Hapus akun permanen'));
      await tester.pumpAndSettle();

      expect(deleted, 1);
      expect(find.text('LOGIN PAGE'), findsOneWidget);
    });

    testWidgets('offers backup first when personal data exists on device', (
      tester,
    ) async {
      var backedUp = 0;
      var deleted = 0;
      await tester.pumpWidget(
        _host(
          summary: const LocalOnlySummary(transactions: 4, accounts: 1),
          onBackup: (_) async => backedUp++,
          onDelete: () async => deleted++,
        ),
      );
      await _openDeleteDialog(tester);

      expect(find.textContaining('4 transaksi, 1 akun'), findsOneWidget);
      await tester.tap(find.text('Simpan cadangan dulu'));
      await tester.pumpAndSettle();

      expect(backedUp, 1);
      expect(deleted, 0);
      expect(find.textContaining('Cadangan dibagikan'), findsOneWidget);

      await tester.tap(find.text('Hapus akun permanen'));
      await tester.pumpAndSettle();
      expect(deleted, 1);
      expect(find.text('LOGIN PAGE'), findsOneWidget);
    });

    testWidgets('shows friendly error when deletion fails', (tester) async {
      await tester.pumpWidget(
        _host(
          onDelete: () async => throw Exception('SocketException: offline'),
        ),
      );
      await _openDeleteDialog(tester);

      await tester.tap(find.text('Hapus akun permanen'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Tidak ada koneksi internet'), findsOneWidget);
      expect(find.text('Pengaturan'), findsOneWidget);
    });
  });

  group('SettingsScreen backup restore', () {
    testWidgets('restores backup file after confirmation', (tester) async {
      await tester.pumpWidget(
        _host(onDelete: () async {}, onRestore: () async => 12),
      );
      await _openTile(tester, 'Pulihkan dari cadangan');

      expect(find.text('Pulihkan cadangan JSON?'), findsOneWidget);
      await tester.tap(find.text('Pilih file'));
      await tester.pumpAndSettle();

      expect(
        find.text('12 baris data berhasil dipulihkan dari cadangan'),
        findsOneWidget,
      );
    });

    testWidgets('shows invalid format error message', (tester) async {
      await tester.pumpWidget(
        _host(
          onDelete: () async {},
          onRestore: () async =>
              throw const FormatException('File bukan cadangan yang valid.'),
        ),
      );
      await _openTile(tester, 'Pulihkan dari cadangan');

      await tester.tap(find.text('Pilih file'));
      await tester.pumpAndSettle();

      expect(find.text('File bukan cadangan yang valid.'), findsOneWidget);
    });
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

Widget _host(Widget child, {ThemeData? theme}) => MaterialApp(
  theme: theme ?? AppTheme.lightTheme,
  home: Scaffold(body: child),
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('id');
  });

  testWidgets('MoneyText formats rupiah and signs positives', (tester) async {
    await tester.pumpWidget(
      _host(
        const Column(
          children: [
            MoneyText(1250000),
            MoneyText(5000, signed: true),
            MoneyText(-5000),
          ],
        ),
      ),
    );
    expect(find.text('Rp 1.250.000'), findsOneWidget);
    expect(find.text('+Rp 5.000'), findsOneWidget);
    expect(find.text('-Rp 5.000'), findsOneWidget);
  });

  testWidgets('AppCard forwards tap and long press', (tester) async {
    var taps = 0, longPresses = 0;
    await tester.pumpWidget(
      _host(
        AppCard(
          onTap: () => taps++,
          onLongPress: () => longPresses++,
          child: const Text('row'),
        ),
      ),
    );
    await tester.tap(find.text('row'));
    await tester.longPress(find.text('row'));
    expect(taps, 1);
    expect(longPresses, 1);
  });

  testWidgets('EmptyState shows its action', (tester) async {
    var pressed = false;
    await tester.pumpWidget(
      _host(
        EmptyState(
          icon: Icons.inbox,
          title: 'Kosong',
          message: 'Belum ada data',
          actionLabel: 'Tambah',
          onAction: () => pressed = true,
        ),
      ),
    );
    expect(find.text('Kosong'), findsOneWidget);
    await tester.tap(find.text('Tambah'));
    expect(pressed, isTrue);
  });

  testWidgets('FilterPill shows chevron only when tappable', (tester) async {
    await tester.pumpWidget(
      _host(
        const Column(
          children: [
            FilterPill(icon: Icons.person, label: 'Personal'),
            FilterPill(icon: Icons.groups, label: 'Grup', onTap: null),
          ],
        ),
      ),
    );
    expect(find.byIcon(Icons.expand_more), findsNothing);

    await tester.pumpWidget(
      _host(FilterPill(icon: Icons.person, label: 'Personal', onTap: () {})),
    );
    expect(find.byIcon(Icons.expand_more), findsOneWidget);
  });

  testWidgets('widgets render in dark theme with the finance palette', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        Builder(
          builder: (context) => Column(
            children: [
              StatTile(
                icon: Icons.savings,
                label: 'Tabungan',
                amount: 100000,
                color: context.finance.saving,
              ),
              const SectionHeader('Judul', actionLabel: 'Lihat semua'),
            ],
          ),
        ),
        theme: AppTheme.darkTheme,
      ),
    );
    expect(find.text('Rp 100.000'), findsOneWidget);
    expect(find.text('Lihat semua'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('colorFromHex falls back on bad input', () {
    const fallback = Colors.teal;
    expect(colorFromHex('#4CAF50', fallback), const Color(0xFF4CAF50));
    expect(colorFromHex(null, fallback), fallback);
    expect(colorFromHex('4CAF50', fallback), fallback);
    expect(colorFromHex('#zzz', fallback), fallback);
  });

  test('FinancePalette maps types to colors', () {
    const p = FinancePalette.light;
    expect(p.forType('income'), p.income);
    expect(p.forType('saving'), p.saving);
    expect(p.forType('transfer_in'), p.transfer);
    expect(p.forType(null, isIncome: true), p.income);
    expect(p.forType(null), p.expense);
  });
}

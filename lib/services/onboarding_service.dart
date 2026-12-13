import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/cashflow_service.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/transaction_recorder.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'db_service.dart';
import 'auth_service.dart';

/// Service untuk handle first-time user onboarding
class OnboardingService {
  static const String _keyOnboardingComplete = 'onboarding_complete';
  static const String _keyCategoriesSetup = 'categories_setup';
  static const String _keyAccountsSetup = 'accounts_setup';
  static const String _keyHintsShown = 'hints_shown';

  static Future<bool> isOnboardingComplete() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyOnboardingComplete) ?? false;
  }

  static Future<void> markOnboardingComplete() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyOnboardingComplete, true);
  }

  static Future<bool> isCategoriesSetup() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyCategoriesSetup) ?? false;
  }

  static Future<bool> isAccountsSetup() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyAccountsSetup) ?? false;
  }

  static Future<bool> areHintsShown() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_keyHintsShown) ?? false;
  }

  /// Show dialog to ask user if they want to auto-generate categories
  static Future<bool?> showCategoriesSetupDialog(BuildContext context) async {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Setup Kategori', 'Set up categories')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Kategori digunakan untuk mengelompokkan transaksi (contoh: Makanan, Transport, Hiburan).',
                'Categories group your entries (for example Food, Transport, Entertainment).',
              ),
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 16),
            Text(
              tr('Apakah Anda ingin:', 'Would you like to:'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, false),
            icon: const CoinVloIcon(
              CoinVloIconKind.manualEdit,
              inheritColor: true,
            ),
            label: Text(tr('Buat Manual', 'Create manually')),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const CoinVloIcon(
              CoinVloIconKind.sparkles,
              inheritColor: true,
            ),
            label: Text(tr('Generate Otomatis', 'Generate automatically')),
          ),
        ],
      ),
    );
  }

  /// Show dialog to ask user if they want to auto-generate default accounts
  static Future<bool?> showAccountsSetupDialog(BuildContext context) async {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Setup Akun & Sumber Dana', 'Set up accounts')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                'Akun/Dompet adalah tempat Anda menyimpan uang (contoh: Bank BCA, Gopay, Tunai).',
                'Accounts are where your money sits (for example a bank, an e-wallet, cash).',
              ),
              style: const TextStyle(fontSize: 14),
            ),
            const SizedBox(height: 16),
            Text(
              tr('Apakah Anda ingin:', 'Would you like to:'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, false),
            icon: const CoinVloIcon(
              CoinVloIconKind.manualEdit,
              inheritColor: true,
            ),
            label: Text(tr('Buat Manual', 'Create manually')),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const CoinVloIcon(
              CoinVloIconKind.sparkles,
              inheritColor: true,
            ),
            label: Text(tr('Generate Otomatis', 'Generate automatically')),
          ),
        ],
      ),
    );
  }

  /// Generate default categories
  static Future<void> generateDefaultCategories() async {
    final db = await DBService.instance.database;
    final userId = AuthService.instance.userId;
    final uuid = const Uuid();
    final now = DateTime.now().millisecondsSinceEpoch;

    final defaultCategories = [
      // Income categories
      {'name': 'Gaji', 'type': 'income', 'keywords': 'salary,gaji,income'},
      {'name': 'Bonus', 'type': 'income', 'keywords': 'bonus,thr'},
      {
        'name': 'Investasi',
        'type': 'income',
        'keywords': 'dividen,bunga,invest',
      },
      {'name': 'Lainnya', 'type': 'income', 'keywords': 'other,lainnya'},

      // Expense categories
      {
        'name': 'Makanan & Minuman',
        'type': 'expense',
        'keywords': 'food,makan,minum,restaurant',
      },
      {
        'name': 'Transport',
        'type': 'expense',
        'keywords': 'transport,bensin,parkir,tol',
      },
      {
        'name': 'Belanja',
        'type': 'expense',
        'keywords': 'shopping,belanja,retail',
      },
      {
        'name': 'Tagihan',
        'type': 'expense',
        'keywords': 'bill,listrik,air,internet',
      },
      {
        'name': 'Hiburan',
        'type': 'expense',
        'keywords': 'entertainment,hiburan,movie',
      },
      {
        'name': 'Kesehatan',
        'type': 'expense',
        'keywords': 'health,doctor,obat',
      },
      {
        'name': 'Pendidikan',
        'type': 'expense',
        'keywords': 'education,sekolah,kursus',
      },
      {'name': 'Lainnya', 'type': 'expense', 'keywords': 'other,lainnya'},
    ];

    for (final cat in defaultCategories) {
      await db.insert('categories', {
        'id': uuid.v4(),
        'name': cat['name'],
        'type': cat['type'],
        'keywords': cat['keywords'],
        'scope': 'personal',
        'userId': userId,
        'createdAt': now,
        'updatedAt': now,
        'version': 1,
      });
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyCategoriesSetup, true);
  }

  /// Generate default accounts
  static Future<void> generateDefaultAccounts() async {
    final db = await DBService.instance.database;
    final uuid = const Uuid();
    final now = DateTime.now().millisecondsSinceEpoch;

    final defaultAccounts = [
      {'name': 'Tunai', 'type': 'cash', 'icon': '💵'},
      {'name': 'Bank', 'type': 'bank', 'icon': '🏦'},
      {'name': 'E-Wallet', 'type': 'ewallet', 'icon': '📱'},
    ];

    for (final acc in defaultAccounts) {
      await db.insert('accounts', {
        'id': uuid.v4(),
        'name': acc['name'],
        'type': acc['type'],
        'icon': acc['icon'],
        'balance': 0,
        'scope': 'personal',
        'groupId': null,
        'createdAt': now,
        'updatedAt': now,
        'version': 1,
      });
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAccountsSetup, true);
  }

  /// Mark categories as manually setup (user chose to create manually)
  static Future<void> markCategoriesManualSetup() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyCategoriesSetup, true);
  }

  /// Mark accounts as manually setup (user chose to create manually)
  static Future<void> markAccountsManualSetup() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyAccountsSetup, true);
  }

  /// Mark hints as shown
  static Future<void> markHintsShown() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyHintsShown, true);
  }

  /// First-run flow. Categories (built in) and the default accounts
  /// (Cash / Unassigned) already exist, so there is nothing to ask: asking a
  /// new user to "generate" them only created duplicates and confusion.
  /// The old dialogs above are kept for reference but no longer shown.
  static Future<String?> showOnboardingFlow(BuildContext context) async {
    await markCategoriesManualSetup();
    await markAccountsManualSetup();
    await markOnboardingComplete();
    if (!context.mounted) return null;

    await CashflowService.instance.ensureLoaded();
    if (!context.mounted) return null;
    var selectedDay = CashflowService.instance.paydayDay.value;
    final cashCtrl = TextEditingController();
    ModalRoute<dynamic>? route;
    String? nextAction;

    try {
      nextAction = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (sheetCtx) {
          route ??= ModalRoute.of(sheetCtx);
          return StatefulBuilder(
            builder: (sheetCtx, setModalState) {
              final cs = Theme.of(sheetCtx).colorScheme;
              final tt = Theme.of(sheetCtx).textTheme;
              final quickDays = [1, 25, 28, 31];
              return Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  MediaQuery.viewInsetsOf(sheetCtx).bottom + 24,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        CoinVloBadge(
                          CoinVloIconKind.assistant,
                          color: cs.primary,
                          size: 40,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                tr(
                                  'Atur CoinVlo dalam 15 detik',
                                  'Set up CoinVlo in 15 seconds',
                                ),
                                style: tt.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                tr(
                                  'Biar langsung tahu batas aman jajan harianmu.',
                                  'See your daily safe-to-spend right away.',
                                ),
                                style: tt.bodySmall?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Text(
                      tr(
                        '1. Kapan tanggal gajianmu?',
                        '1. When is your payday?',
                      ),
                      style: tt.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final d in quickDays)
                          ChoiceChip(
                            label: Text(
                              d == 31
                                  ? tr('Akhir bulan', 'Month end')
                                  : tr('Tgl $d', 'Day $d'),
                            ),
                            selected: selectedDay == d,
                            onSelected: (_) =>
                                setModalState(() => selectedDay = d),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      tr(
                        '2. Saldo awal siap pakai (opsional)',
                        '2. Starting spendable cash (optional)',
                      ),
                      style: tt.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: cashCtrl,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        hintText: tr('Contoh: 2000000', 'Example: 2000000'),
                        prefixText: CurrencyService.instance.spec.value.symbol,
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.pop(sheetCtx, 'home'),
                            child: Text(tr('Ke Beranda', 'Go Home')),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => Navigator.pop(sheetCtx, 'chat'),
                            child: Text(tr('Mulai di Chat →', 'Try Chat →')),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              );
            },
          );
        },
      );

      await CashflowService.instance.setPaydayDay(selectedDay);

      final startingAmt = parseFlexibleAmount(cashCtrl.text);
      if (startingAmt != null && startingAmt > 0) {
        final accounts = await DBService.instance.getAccounts();
        final cashAcc = accounts
            .where((a) => !a.id.startsWith('saving_'))
            .firstOrNull;
        if (cashAcc != null) {
          final diff = startingAmt - cashAcc.balance;
          if (diff.abs() > 0.01) {
            final now = DateTime.now();
            await TransactionRecorder.record(
              TransactionModel(
                id: 'onb_${const Uuid().v4()}',
                amount: diff.abs(),
                currency: CurrencyService.instance.code,
                category: tr('Saldo Awal', 'Opening Balance'),
                description: tr(
                  'Saldo awal saat onboarding',
                  'Opening balance from onboarding',
                ),
                date: now,
                createdAt: now,
                isIncome: diff > 0,
                type: diff > 0 ? 'adjustment_in' : 'adjustment_out',
                accountId: cashAcc.id,
              ),
            );
          }
        }
      }
      return nextAction;
    } finally {
      disposeAfterRoute(route, [cashCtrl]);
    }
  }
}

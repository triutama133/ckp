import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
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
        title: const Text('Setup Kategori'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Kategori digunakan untuk mengelompokkan transaksi '
              '(contoh: Makanan, Transport, Hiburan).',
              style: TextStyle(fontSize: 14),
            ),
            SizedBox(height: 16),
            Text(
              'Apakah Anda ingin:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, false),
            icon: const Icon(Icons.edit),
            label: const Text('Buat Manual'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.auto_awesome),
            label: const Text('Generate Otomatis'),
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
        title: const Text('Setup Akun & Sumber Dana'),
        content: const Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Akun/Dompet adalah tempat Anda menyimpan uang '
              '(contoh: Bank BCA, Gopay, Tunai).',
              style: TextStyle(fontSize: 14),
            ),
            SizedBox(height: 16),
            Text(
              'Apakah Anda ingin:',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          TextButton.icon(
            onPressed: () => Navigator.pop(ctx, false),
            icon: const Icon(Icons.edit),
            label: const Text('Buat Manual'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.auto_awesome),
            label: const Text('Generate Otomatis'),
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

  /// Show complete onboarding flow
  static Future<void> showOnboardingFlow(BuildContext context) async {
    // 1. Categories setup
    final setupCategories = await showCategoriesSetupDialog(context);
    if (setupCategories == true) {
      await generateDefaultCategories();
    } else {
      await markCategoriesManualSetup();
    }

    if (!context.mounted) return;

    // 2. Accounts setup
    final setupAccounts = await showAccountsSetupDialog(context);
    if (setupAccounts == true) {
      await generateDefaultAccounts();
    } else {
      await markAccountsManualSetup();
    }

    // 3. Mark onboarding complete
    await markOnboardingComplete();

    if (!context.mounted) return;

    // 4. Show welcome message
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          '🎉 Setup selesai! Selamat menggunakan Catatan Keuangan Pintar',
        ),
        duration: Duration(seconds: 3),
      ),
    );
  }
}

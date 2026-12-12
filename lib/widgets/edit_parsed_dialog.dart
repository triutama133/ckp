import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

/// "05/12/2026" (day/month/year) to a date, or null when it is blank or does
/// not look like one. A missing or bad year falls back to this year.
DateTime? parseDayMonthYear(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final parts = text.split('/');
  if (parts.length != 3) return null;
  final d = int.tryParse(parts[0]) ?? 0;
  final m = int.tryParse(parts[1]) ?? 0;
  final y = int.tryParse(parts[2]) ?? DateTime.now().year;
  if (d <= 0 || m <= 0) return null;
  return DateTime(y, m, d);
}

/// Edit what Chat understood from a line (type, amount, category, date)
/// before it is saved. Returns the edited copy, or null when cancelled.
Future<ParsedTransaction?> showEditParsedTransactionDialog(
  BuildContext context,
  ParsedTransaction parsedPart,
) async {
  if (!context.mounted) return null;

  final isWhole =
      (parsedPart.amount - parsedPart.amount.truncateToDouble()).abs() < 0.005;
  final amountCtrl = TextEditingController(
    text: isWhole
        ? parsedPart.amount.toStringAsFixed(0)
        : parsedPart.amount.toStringAsFixed(2),
  );
  final categoryCtrl = TextEditingController(text: parsedPart.category ?? '');
  final dateCtrl = TextEditingController(
    text: parsedPart.date != null
        ? DateFormat('dd/MM/yyyy').format(parsedPart.date!)
        : '',
  );
  String txTypeValue = parsedPart.type;

  ModalRoute<dynamic>? route;
  try {
    final result = await showDialog<ParsedTransaction?>(
      context: context,
      builder: (ctx) {
        route ??= ModalRoute.of(ctx);
        return StatefulBuilder(
          builder: (ctx, setStateDialog) => AlertDialog(
            title: Text(tr('Edit Transaksi', 'Edit Transaction')),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SearchableDropdown<String>(
                    initialValue: txTypeValue,
                    decoration: InputDecoration(labelText: tr('Tipe', 'Type')),
                    items: [
                      DropdownMenuItem(
                        value: 'expense',
                        child: Text(tr('Pengeluaran', 'Expense')),
                      ),
                      DropdownMenuItem(
                        value: 'income',
                        child: Text(tr('Pendapatan', 'Income')),
                      ),
                      DropdownMenuItem(
                        value: 'saving',
                        child: Text(tr('Tabungan', 'Savings')),
                      ),
                      DropdownMenuItem(
                        value: 'investment',
                        child: Text(tr('Investasi', 'Investment')),
                      ),
                    ],
                    onChanged: (v) =>
                        setStateDialog(() => txTypeValue = v ?? 'expense'),
                  ),
                  TextField(
                    controller: amountCtrl,
                    decoration: InputDecoration(
                      labelText: tr('Nominal', 'Amount'),
                    ),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                  ),
                  TextField(
                    controller: categoryCtrl,
                    decoration: InputDecoration(
                      labelText: tr('Kategori', 'Category'),
                    ),
                  ),
                  TextField(
                    controller: dateCtrl,
                    decoration: InputDecoration(
                      labelText: tr(
                        'Tanggal (dd/MM/yyyy)',
                        'Date (dd/MM/yyyy)',
                      ),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(null),
                child: Text(tr('Batal', 'Cancel')),
              ),
              ElevatedButton(
                onPressed: () {
                  final editedAmount =
                      parseFlexibleAmount(amountCtrl.text) ?? parsedPart.amount;
                  final editedDate = parseDayMonthYear(dateCtrl.text);

                  final edited = parsedPart.copyWith(
                    amount: editedAmount,
                    category: categoryCtrl.text.trim().isEmpty
                        ? parsedPart.category
                        : categoryCtrl.text.trim(),
                    date: editedDate ?? parsedPart.date,
                    isIncome: txTypeValue == 'income',
                    type: txTypeValue,
                  );
                  Navigator.of(ctx).pop(edited);
                },
                child: Text(tr('Simpan', 'Save')),
              ),
            ],
          ),
        );
      },
    );
    return result;
  } finally {
    disposeAfterRoute(route, [amountCtrl, categoryCtrl, dateCtrl]);
  }
}

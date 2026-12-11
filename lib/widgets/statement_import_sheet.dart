import 'package:flutter/material.dart';

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/statement_import_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

/// Opens a file picker for a bank/e-wallet CSV statement, parses & deduplicates
/// entries against CoinVlo's existing ledger, and previews rows for 1-tap import.
Future<int> pickAndImportStatementCsv(
  BuildContext context, {
  String? groupId,
}) async {
  final targetGroup = groupId ?? ActiveSpace.instance.groupId.value;
  final csvText = await StatementImportService.instance.pickCsvContent();
  if (csvText == null || !context.mounted) return 0;

  final summary = await StatementImportService.instance.parseAndDeduplicateCsv(
    csvText,
    groupId: targetGroup,
  );
  if (!context.mounted) return 0;

  if (summary.rows.isEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          tr(
            'Tidak ditemukan baris transaksi yang valid pada file CSV tersebut.',
            'No valid transaction rows found in that CSV file.',
          ),
        ),
      ),
    );
    return 0;
  }

  final imported = await showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) =>
        _StatementPreviewSheet(summary: summary, groupId: targetGroup),
  );
  return imported ?? 0;
}

class _StatementPreviewSheet extends StatefulWidget {
  final StatementParseSummary summary;
  final String? groupId;

  const _StatementPreviewSheet({required this.summary, this.groupId});

  @override
  State<_StatementPreviewSheet> createState() => _StatementPreviewSheetState();
}

class _StatementPreviewSheetState extends State<_StatementPreviewSheet> {
  late List<ParsedStatementRow> _rows;
  List<Account> _accounts = const [];
  String? _accountId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _rows = [...widget.summary.rows];
    _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    final all = await DBService.instance.getAccounts();
    final scoped = all.where((a) {
      if (DBService.instance.isVirtualUnassignedAccountId(a.id)) return false;
      if (widget.groupId != null) {
        return a.scope == 'group' && a.groupId == widget.groupId;
      }
      return a.scope == 'personal' || a.groupId == null;
    }).toList();
    // Default to the account this person uses most, so a statement does not
    // land in "Unassigned" by accident.
    String? preferred;
    if (scoped.length == 1) {
      preferred = scoped.first.id;
    } else if (scoped.isNotEmpty) {
      try {
        final db = await DBService.instance.database;
        final rows = await db.rawQuery(
          'SELECT accountId, COUNT(1) AS c FROM transactions '
          'WHERE accountId IS NOT NULL AND deletedAt IS NULL '
          'GROUP BY accountId ORDER BY c DESC',
        );
        final ids = scoped.map((a) => a.id).toSet();
        for (final r in rows) {
          final id = r['accountId'] as String?;
          if (id != null && ids.contains(id)) {
            preferred = id;
            break;
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _accounts = scoped;
      _accountId = preferred;
    });
  }

  Future<void> _commit() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final count = await StatementImportService.instance.commitRows(
        _rows,
        accountId: _accountId,
        groupId: widget.groupId,
      );
      if (mounted) Navigator.pop(context, count);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final selectedCount = _rows.where((r) => r.selected).length;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CoinVloBadge(
                  CoinVloIconKind.history,
                  color: cs.primary,
                  size: 36,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(
                          'Pratinjau Impor Mutasi CSV',
                          'CSV Statement Preview',
                        ),
                        style: tt.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        tr(
                          '${widget.summary.newCount} baru · ${widget.summary.duplicateCount} duplikat dilewati otomatis',
                          '${widget.summary.newCount} new · ${widget.summary.duplicateCount} duplicates skipped',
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
            if (_accounts.isNotEmpty) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _accountId,
                decoration: InputDecoration(
                  labelText: tr('Masukkan ke akun', 'Target account'),
                  isDense: true,
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(tr('Tanpa akun spesifik', 'Unassigned')),
                  ),
                  for (final a in _accounts)
                    DropdownMenuItem<String?>(value: a.id, child: Text(a.name)),
                ],
                onChanged: (v) => setState(() => _accountId = v),
              ),
            ],
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.45,
              ),
              child: ListView.builder(
                shrinkWrap: true,
                itemCount: _rows.length,
                itemBuilder: (ctx, i) {
                  final r = _rows[i];
                  return CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: r.selected,
                    onChanged: (v) {
                      setState(() {
                        _rows[i] = r.copyWith(selected: v ?? false);
                      });
                    },
                    title: Text(
                      r.description,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      '${formatLocalizedDate(r.date, 'd MMM yyyy')} · ${r.category}${r.isDuplicate ? tr(' · Sudah tercatat', ' · Already logged') : ''}',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    secondary: Text(
                      '${r.isIncome ? '+' : '-'}${formatCurrency(r.amount)}',
                      style: tt.labelLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: r.isIncome ? f.income : f.expense,
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _saving || selectedCount == 0 ? null : _commit,
                child: Text(
                  _saving
                      ? tr('Mengimpor...', 'Importing...')
                      : tr(
                          'Impor $selectedCount Transaksi',
                          'Import $selectedCount Entries',
                        ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

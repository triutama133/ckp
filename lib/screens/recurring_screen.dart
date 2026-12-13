import 'dart:async';
import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:catatan_keuangan_pintar/widgets/category_badge.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/currency_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/recurring_rules.dart';
import 'package:catatan_keuangan_pintar/services/recurring_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/space_switcher.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

class RecurringSnapshot {
  final List<RecurringRule> rules;
  final List<String> expenseCategories;
  final List<String> incomeCategories;
  final List<Account> accounts;
  final String? groupId;

  const RecurringSnapshot({
    required this.rules,
    required this.expenseCategories,
    required this.incomeCategories,
    required this.accounts,
    required this.groupId,
  });
}

class RecurringScreen extends StatefulWidget {
  final Future<RecurringSnapshot> Function()? loadSnapshotFn;
  final Future<void> Function(RecurringRule rule)? saveRuleFn;
  final Future<void> Function(String id)? deleteRuleFn;
  final Future<void> Function(RecurringRule rule)? recordFn;
  final Future<void> Function(RecurringRule rule)? skipFn;
  final bool showSpaceSwitcher;

  const RecurringScreen({
    super.key,
    this.loadSnapshotFn,
    this.saveRuleFn,
    this.deleteRuleFn,
    this.recordFn,
    this.skipFn,
    this.showSpaceSwitcher = true,
  });

  @override
  State<RecurringScreen> createState() => _RecurringScreenState();
}

class _RecurringScreenState extends State<RecurringScreen> {
  static const List<String> _fallbackExpenseCategories = [
    'Bills',
    'Groceries',
    'Food & Drinks',
    'Transport',
    'Entertainment',
    'Health',
    'Other',
  ];
  static const List<String> _fallbackIncomeCategories = [
    'Salary',
    'Business & Freelance',
    'Bonus',
    'Investment Returns',
    'Other Income',
  ];

  RecurringSnapshot? _snapshot;
  bool _loading = true;
  String? _busyRuleId;
  StreamSubscription<RealtimeChangeEvent>? _syncSub;

  @override
  void initState() {
    super.initState();
    if (widget.loadSnapshotFn == null) {
      ActiveSpace.instance.groupId.addListener(_onSpaceChanged);
      _syncSub = RealtimeSyncService.instance.onChange.listen((event) {
        if (event.table == 'recurring_rules' ||
            event.table == 'transactions' ||
            event.table == 'accounts' ||
            event.table == 'categories') {
          _load();
        }
      });
    }
    _load();
  }

  @override
  void dispose() {
    if (widget.loadSnapshotFn == null) {
      ActiveSpace.instance.groupId.removeListener(_onSpaceChanged);
    }
    _syncSub?.cancel();
    super.dispose();
  }

  void _onSpaceChanged() {
    if (mounted) _load();
  }

  Future<RecurringSnapshot> _defaultLoadSnapshot() async {
    final groupId = ActiveSpace.instance.groupId.value;
    final db = DBService.instance;
    final rules = await db.getRecurringRules(groupId: groupId);
    final categories = await db.getCategories(
      groupId: groupId,
      includePersonal: groupId == null,
      includeGroup: groupId != null,
    );
    final rawAccounts = await db.getAccountsWithSavings(groupId: groupId);
    final accounts = rawAccounts
        .where(
          (a) =>
              !a.id.startsWith('saving_') &&
              !db.isVirtualUnassignedAccountId(a.id),
        )
        .toList();

    final expenseCats = categories
        .where((c) => c.type == 'expense')
        .map((c) => c.name)
        .toSet()
        .toList();
    final incomeCats = categories
        .where((c) => c.type == 'income')
        .map((c) => c.name)
        .toSet()
        .toList();

    return RecurringSnapshot(
      rules: rules,
      expenseCategories: expenseCats.isEmpty
          ? _fallbackExpenseCategories
          : expenseCats,
      incomeCategories: incomeCats.isEmpty
          ? _fallbackIncomeCategories
          : incomeCats,
      accounts: accounts,
      groupId: groupId,
    );
  }

  Future<void> _load() async {
    if (mounted && _snapshot == null) {
      setState(() => _loading = true);
    }
    try {
      final snap = await (widget.loadSnapshotFn ?? _defaultLoadSnapshot)();
      if (!mounted) return;
      setState(() {
        _snapshot = snap;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _saveRule(RecurringRule rule) async {
    if (widget.saveRuleFn != null) {
      await widget.saveRuleFn!(rule);
    } else {
      await DBService.instance.upsertRecurringRule(rule);
      RealtimeSyncService.instance.notifyLocalChange(
        table: 'recurring_rules',
        id: rule.id,
      );
    }
    await _load();
  }

  Future<void> _deleteRule(String id) async {
    if (widget.deleteRuleFn != null) {
      await widget.deleteRuleFn!(id);
    } else {
      await DBService.instance.deleteRecurringRule(id);
      RealtimeSyncService.instance.notifyLocalChange(
        table: 'recurring_rules',
        id: id,
        eventType: 'DELETE',
      );
    }
    await _load();
  }

  Future<void> _handleRecord(RecurringRule rule) async {
    if (_busyRuleId != null) return;
    setState(() => _busyRuleId = rule.id);
    try {
      if (widget.recordFn != null) {
        await widget.recordFn!(rule);
      } else {
        await RecurringService.instance.recordPayment(rule);
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'recurring_rules',
          id: rule.id,
        );
      }
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${rule.title} dicatat dan jadwal dimajukan')),
      );
    } finally {
      if (mounted) setState(() => _busyRuleId = null);
    }
  }

  Future<void> _handleSkip(RecurringRule rule) async {
    if (_busyRuleId != null) return;
    setState(() => _busyRuleId = rule.id);
    try {
      if (widget.skipFn != null) {
        await widget.skipFn!(rule);
      } else {
        await RecurringService.instance.skipOccurrence(rule);
        RealtimeSyncService.instance.notifyLocalChange(
          table: 'recurring_rules',
          id: rule.id,
        );
      }
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${rule.title} dilewati ke periode berikutnya')),
      );
    } finally {
      if (mounted) setState(() => _busyRuleId = null);
    }
  }

  Future<void> _openEditor([RecurringRule? existing]) async {
    final snap = _snapshot;
    if (snap == null) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _RecurringEditorSheet(
        existing: existing,
        snapshot: snap,
        onSave: _saveRule,
        onDelete: existing == null ? null : () => _deleteRule(existing.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rules = _snapshot?.rules ?? const <RecurringRule>[];
    final accountsById = {
      for (final a in _snapshot?.accounts ?? const <Account>[]) a.id: a.name,
    };

    return Scaffold(
      appBar: AppBar(title: Text(tr('Tagihan & Rutin', 'Bills & Recurring'))),
      // The empty state already has its own big button.
      floatingActionButton: (!_loading && rules.isEmpty)
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add_rounded),
              label: Text(tr('Tambah Rutin', 'Add Recurring')),
            ),
      body: Column(
        children: [
          if (widget.showSpaceSwitcher)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: SpaceSwitcher(),
            ),
          Expanded(
            child: _loading
                ? ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: 4,
                    separatorBuilder: (_, _) => const SizedBox(height: 12),
                    itemBuilder: (_, i) => Skeleton(height: i == 0 ? 110 : 96),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: rules.isEmpty
                        ? ListView(
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              const SizedBox(height: 48),
                              EmptyState(
                                icon: Icons.event_repeat_rounded,
                                customIcon: CoinVloIconKind.recurring,
                                title: tr(
                                  'Belum ada tagihan atau jadwal rutin',
                                  'No bills or recurring rules yet',
                                ),
                                message: tr(
                                  'Catat tagihan bulanan, langganan, atau pemasukan tetap agar tidak terlewat.',
                                  'Track monthly bills, subscriptions, or regular income so nothing slips through.',
                                ),
                                actionLabel: tr(
                                  'Tambah Rutin',
                                  'Add Recurring',
                                ),
                                onAction: () => _openEditor(),
                              ),
                            ],
                          )
                        : _buildRuleList(rules, accountsById),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildRuleList(
    List<RecurringRule> rules,
    Map<String, String> accountsById,
  ) {
    final now = DateTime.now();
    final active = rules.where((r) => r.isActive).toList();
    final inactive = rules.where((r) => !r.isActive).toList();

    final grouped = <DueUrgency, List<RecurringRule>>{
      DueUrgency.overdue: [],
      DueUrgency.dueToday: [],
      DueUrgency.upcoming: [],
      DueUrgency.scheduled: [],
    };
    for (final rule in active) {
      grouped[classifyDue(rule.nextDueDate, now: now)]!.add(rule);
    }

    final projectedOutflow = projectedUpcomingOutflow(rules, now: now);

    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        _RecurringSummaryCard(
          projectedOutflow: projectedOutflow,
          activeCount: active.length,
          overdueCount: grouped[DueUrgency.overdue]!.length,
          dueTodayCount: grouped[DueUrgency.dueToday]!.length,
        ),
        const SizedBox(height: 20),
        for (final urgency in DueUrgency.values)
          if (grouped[urgency]!.isNotEmpty) ...[
            SectionHeader(_urgencyHeader(urgency)),
            ...grouped[urgency]!.map(
              (rule) => Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _RecurringRuleTile(
                  rule: rule,
                  urgency: urgency,
                  accountName: rule.accountId != null
                      ? accountsById[rule.accountId]
                      : null,
                  busy: _busyRuleId == rule.id,
                  onTap: () => _openEditor(rule),
                  onRecord: () => _handleRecord(rule),
                  onSkip: () => _handleSkip(rule),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
        if (inactive.isNotEmpty) ...[
          SectionHeader(tr('Nonaktif', 'Paused')),
          ...inactive.map(
            (rule) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _RecurringRuleTile(
                rule: rule,
                urgency: null,
                accountName: rule.accountId != null
                    ? accountsById[rule.accountId]
                    : null,
                busy: _busyRuleId == rule.id,
                onTap: () => _openEditor(rule),
                onRecord: null,
                onSkip: null,
              ),
            ),
          ),
        ],
      ],
    );
  }

  static String _urgencyHeader(DueUrgency urgency) {
    return switch (urgency) {
      DueUrgency.overdue => tr('Terlambat', 'Overdue'),
      DueUrgency.dueToday => tr('Jatuh tempo hari ini', 'Due today'),
      DueUrgency.upcoming => tr('Dalam 7 hari', 'Due in 7 days'),
      DueUrgency.scheduled => tr('Terjadwal', 'Scheduled'),
    };
  }
}

class _RecurringSummaryCard extends StatelessWidget {
  final double projectedOutflow;
  final int activeCount;
  final int overdueCount;
  final int dueTodayCount;

  const _RecurringSummaryCard({
    required this.projectedOutflow,
    required this.activeCount,
    required this.overdueCount,
    required this.dueTodayCount,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return AppCard(
      color: cs.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'Estimasi tagihan 30 hari ke depan',
              'Estimated bills in the next 30 days',
            ),
            style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          MoneyText(
            projectedOutflow,
            style: tt.headlineSmall?.copyWith(fontWeight: FontWeight.w800),
            color: context.finance.expense,
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _MiniBadge(
                label: tr('$activeCount jadwal aktif', '$activeCount active'),
                background: cs.surfaceContainerHigh,
                foreground: cs.onSurface,
              ),
              if (overdueCount > 0)
                _MiniBadge(
                  label: tr('$overdueCount terlambat', '$overdueCount overdue'),
                  background: cs.errorContainer,
                  foreground: cs.onErrorContainer,
                ),
              if (dueTodayCount > 0)
                _MiniBadge(
                  label: tr(
                    '$dueTodayCount jatuh tempo hari ini',
                    '$dueTodayCount due today',
                  ),
                  background: context.finance.gold.withValues(alpha: 0.16),
                  foreground: context.finance.gold,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _RecurringRuleTile extends StatelessWidget {
  final RecurringRule rule;
  final DueUrgency? urgency;
  final String? accountName;
  final bool busy;
  final VoidCallback onTap;
  final VoidCallback? onRecord;
  final VoidCallback? onSkip;

  const _RecurringRuleTile({
    required this.rule,
    required this.urgency,
    required this.accountName,
    required this.busy,
    required this.onTap,
    required this.onRecord,
    required this.onSkip,
  });

  String _formatDate(DateTime d) => formatLocalizedDate(d, 'd MMM yyyy');

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final fin = context.finance;
    final amountColor = rule.isIncome ? fin.income : fin.expense;
    final (badgeText, badgeBg, badgeFg) = _badgeInfo(context, urgency);

    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(
                rule.isIncome
                    ? Icons.arrow_downward_rounded
                    : Icons.receipt_long_rounded,
                color: amountColor,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            rule.title,
                            style: tt.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: 8),
                        _MiniBadge(
                          label: badgeText,
                          background: badgeBg,
                          foreground: badgeFg,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${frequencyLabel(rule.frequency)} • ${_formatDate(rule.nextDueDate)}',
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    if ((rule.category != null && rule.category!.isNotEmpty) ||
                        accountName != null ||
                        rule.autoCreate) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          if (rule.category != null &&
                              rule.category!.isNotEmpty)
                            _MiniBadge(
                              label: categoryLabel(rule.category!),
                              background: cs.surfaceContainerHigh,
                              foreground: cs.onSurfaceVariant,
                            ),
                          if (accountName != null)
                            _MiniBadge(
                              label: accountName!,
                              background: cs.surfaceContainerHigh,
                              foreground: cs.onSurfaceVariant,
                            ),
                          if (rule.autoCreate)
                            _MiniBadge(
                              label: tr('Otomatis', 'Automatic'),
                              background: cs.primaryContainer,
                              foreground: cs.onPrimaryContainer,
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              MoneyText(
                rule.amount,
                signed: rule.isIncome,
                color: amountColor,
                style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          if (rule.isActive && onRecord != null && onSkip != null) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton.icon(
                  onPressed: busy ? null : onSkip,
                  icon: const Icon(Icons.skip_next_rounded, size: 18),
                  label: Text(tr('Lewati', 'Skip')),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed: busy ? null : onRecord,
                  icon: const Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                  ),
                  label: Text(tr('Catat', 'Record')),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  (String, Color, Color) _badgeInfo(BuildContext context, DueUrgency? u) {
    final cs = Theme.of(context).colorScheme;
    if (u == null) {
      return (
        tr('Nonaktif', 'Paused'),
        cs.surfaceContainerHigh,
        cs.onSurfaceVariant,
      );
    }
    return switch (u) {
      DueUrgency.overdue => (
        tr('Terlambat', 'Overdue'),
        cs.errorContainer,
        cs.onErrorContainer,
      ),
      DueUrgency.dueToday => (
        tr('Hari ini', 'Today'),
        context.finance.gold.withValues(alpha: 0.16),
        context.finance.gold,
      ),
      DueUrgency.upcoming => (
        tr('Segera', 'Soon'),
        cs.primaryContainer,
        cs.onPrimaryContainer,
      ),
      DueUrgency.scheduled => (
        tr('Terjadwal', 'Scheduled'),
        cs.surfaceContainerHigh,
        cs.onSurfaceVariant,
      ),
    };
  }
}

class _MiniBadge extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;

  const _MiniBadge({
    required this.label,
    required this.background,
    required this.foreground,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: foreground,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _RecurringEditorSheet extends StatefulWidget {
  final RecurringRule? existing;
  final RecurringSnapshot snapshot;
  final Future<void> Function(RecurringRule rule) onSave;
  final Future<void> Function()? onDelete;

  const _RecurringEditorSheet({
    required this.existing,
    required this.snapshot,
    required this.onSave,
    this.onDelete,
  });

  @override
  State<_RecurringEditorSheet> createState() => _RecurringEditorSheetState();
}

class _RecurringEditorSheetState extends State<_RecurringEditorSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late String _type;
  String? _category;
  String? _accountId;
  late String _frequency;
  late DateTime _nextDueDate;
  late bool _autoCreate;
  late bool _isActive;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _titleController = TextEditingController(text: e?.title ?? '');
    _amountController = TextEditingController(
      text: e != null ? e.amount.toStringAsFixed(0) : '',
    );
    _type = e?.type ?? 'expense';
    _category = e?.category;
    _accountId = e?.accountId;
    _frequency = e?.frequency ?? 'monthly';
    _nextDueDate = e?.nextDueDate ?? DateTime.now();
    _autoCreate = e?.autoCreate ?? false;
    _isActive = e?.isActive ?? true;
    _syncCategoryWithType();
    if (_accountId != null &&
        !widget.snapshot.accounts.any((a) => a.id == _accountId)) {
      _accountId = null;
    }
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  List<String> get _categoriesForType {
    final base = _type == 'income'
        ? widget.snapshot.incomeCategories
        : widget.snapshot.expenseCategories;
    if (_category != null &&
        _category!.isNotEmpty &&
        !base.contains(_category)) {
      return [_category!, ...base];
    }
    return base;
  }

  void _syncCategoryWithType() {
    final opts = _categoriesForType;
    if (_category == null || !opts.contains(_category)) {
      _category = opts.isNotEmpty ? opts.first : null;
    }
  }

  String _formatDate(DateTime d) => formatLocalizedDate(d, 'd MMM yyyy');

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _nextDueDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked != null && mounted) {
      setState(() => _nextDueDate = picked);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _saving) return;
    final cleanDigits = _amountController.text.replaceAll(
      RegExp(r'[^0-9.]'),
      '',
    );
    final amount = double.tryParse(cleanDigits) ?? 0;
    if (amount <= 0) return;

    setState(() => _saving = true);
    final now = DateTime.now();
    final existing = widget.existing;
    final rule = RecurringRule(
      id: existing?.id ?? const Uuid().v4(),
      title: _titleController.text.trim(),
      amount: amount,
      type: _type,
      category: _category,
      accountId: _accountId,
      frequency: _frequency,
      nextDueDate: _nextDueDate,
      isActive: _isActive,
      autoCreate: _autoCreate,
      scope: widget.snapshot.groupId == null ? 'personal' : 'group',
      groupId: widget.snapshot.groupId,
      userId: existing?.userId,
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      version: (existing?.version ?? 0) + 1,
    );

    await widget.onSave(rule);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _confirmDelete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Hapus jadwal rutin?', 'Delete recurring schedule?')),
        content: Text(
          tr(
            'Hapus "${widget.existing?.title ?? ''}" dari daftar?',
            'Remove "${widget.existing?.title ?? ''}" from the list?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Batal', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Hapus', 'Delete')),
          ),
        ],
      ),
    );
    if (confirmed == true && widget.onDelete != null) {
      await widget.onDelete!();
      if (mounted) Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final cats = _categoriesForType;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, bottomInset + 20),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.existing == null
                    ? tr('Tambah Tagihan / Rutin', 'Add Bill / Recurring')
                    : tr('Ubah Tagihan / Rutin', 'Edit Bill / Recurring'),
                style: Theme.of(
                  context,
                ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 16),
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(
                    value: 'expense',
                    label: Text(tr('Pengeluaran', 'Expense')),
                    icon: const CoinVloIcon(
                      CoinVloIconKind.history,
                      inheritColor: true,
                    ),
                  ),
                  ButtonSegment(
                    value: 'income',
                    label: Text(tr('Pemasukan', 'Income')),
                    icon: const Icon(Icons.arrow_downward_rounded),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (sel) {
                  setState(() {
                    _type = sel.first;
                    _category = null;
                    _syncCategoryWithType();
                  });
                },
              ),
              const SizedBox(height: 14),
              TextFormField(
                controller: _titleController,
                decoration: InputDecoration(
                  labelText: tr('Nama tagihan / rutin', 'Bill / rule name'),
                  hintText: tr(
                    'Misal: Listrik PLN, Kos, Gaji',
                    'e.g. Rent, Netflix, Salary',
                  ),
                ),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? tr('Wajib diisi', 'Required')
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: tr(
                    'Nominal (${CurrencyService.instance.code})',
                    'Amount (${CurrencyService.instance.code})',
                  ),
                  hintText:
                      CurrencyService.instance.spec.value.decimalDigits > 0
                      ? '25.00'
                      : '500000',
                ),
                validator: (v) {
                  final clean = (v ?? '').replaceAll(RegExp(r'[^0-9.]'), '');
                  final n = double.tryParse(clean) ?? 0;
                  return n <= 0
                      ? tr(
                          'Masukkan nominal lebih dari 0',
                          'Enter an amount > 0',
                        )
                      : null;
                },
              ),
              const SizedBox(height: 12),
              if (cats.isNotEmpty)
                SearchableDropdown<String>(
                  initialValue: _category,
                  decoration: InputDecoration(
                    labelText: tr('Kategori', 'Category'),
                  ),
                  items: cats
                      .map(
                        (c) => DropdownMenuItem(
                          value: c,
                          child: Text(categoryLabel(c)),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setState(() => _category = v),
                ),
              const SizedBox(height: 12),
              SearchableDropdown<String?>(
                initialValue: _accountId,
                decoration: InputDecoration(
                  labelText: tr('Akun (opsional)', 'Account (optional)'),
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(
                      tr('Tanpa akun spesifik', 'No specific account'),
                    ),
                  ),
                  ...widget.snapshot.accounts.map(
                    (a) => DropdownMenuItem<String?>(
                      value: a.id,
                      child: Text(a.name),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _accountId = v),
              ),
              const SizedBox(height: 12),
              SearchableDropdown<String>(
                initialValue: _frequency,
                decoration: InputDecoration(
                  labelText: tr('Frekuensi', 'Frequency'),
                ),
                items: [
                  DropdownMenuItem(
                    value: 'weekly',
                    child: Text(tr('Mingguan', 'Weekly')),
                  ),
                  DropdownMenuItem(
                    value: 'monthly',
                    child: Text(tr('Bulanan', 'Monthly')),
                  ),
                  DropdownMenuItem(
                    value: 'yearly',
                    child: Text(tr('Tahunan', 'Yearly')),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) setState(() => _frequency = v);
                },
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr('Jatuh tempo berikutnya', 'Next due date')),
                subtitle: Text(_formatDate(_nextDueDate)),
                trailing: const Icon(Icons.calendar_today_rounded),
                onTap: _pickDate,
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  tr(
                    'Catat otomatis saat jatuh tempo',
                    'Auto-record on due date',
                  ),
                ),
                subtitle: Text(
                  tr(
                    'Buat transaksi otomatis saat aplikasi dibuka pada hari H',
                    'Create transaction automatically when opening the app on due date',
                  ),
                ),
                value: _autoCreate,
                onChanged: (v) => setState(() => _autoCreate = v),
              ),
              if (widget.existing != null)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Jadwal aktif', 'Active schedule')),
                  value: _isActive,
                  onChanged: (v) => setState(() => _isActive = v),
                ),
              const SizedBox(height: 16),
              Row(
                children: [
                  if (widget.onDelete != null) ...[
                    TextButton.icon(
                      onPressed: _saving ? null : _confirmDelete,
                      icon: const Icon(Icons.delete_outline_rounded),
                      label: Text(tr('Hapus', 'Delete')),
                    ),
                    const Spacer(),
                  ],
                  Expanded(
                    flex: widget.onDelete != null ? 0 : 1,
                    child: FilledButton(
                      onPressed: _saving ? null : _submit,
                      child: Text(tr('Simpan', 'Save')),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

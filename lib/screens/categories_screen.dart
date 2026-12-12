import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'dart:async';
import 'package:catatan_keuangan_pintar/widgets/searchable_dropdown.dart';
import 'package:catatan_keuangan_pintar/widgets/category_badge.dart';
import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/parser_service.dart';
import 'package:catatan_keuangan_pintar/services/fasttext_service.dart';
import 'package:catatan_keuangan_pintar/services/builtin_categories.dart';
import 'package:catatan_keuangan_pintar/services/tutorial_service.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';
import 'package:showcaseview/showcaseview.dart';

class CategoriesScreen extends StatefulWidget {
  final String? accountId;
  final String? accountName;

  const CategoriesScreen({super.key, this.accountId, this.accountName});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  final _uuid = const Uuid();
  List<Category> _cats = [];
  List<Group> _groups = [];
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  // Account filter: 'all', 'global', or account ID
  String _accountFilter = 'all';
  bool _categoriesTourStarted = false;
  BuildContext? _showcaseContext;
  final GlobalKey _filterShowcaseKey = GlobalKey();
  final GlobalKey _searchShowcaseKey = GlobalKey();
  final GlobalKey _listShowcaseKey = GlobalKey();
  final GlobalKey _addShowcaseKey = GlobalKey();

  late final StreamSubscription _realtimeSub;

  @override
  void initState() {
    super.initState();
    _loadGroups();
    _load();
    _searchCtrl.addListener(() {
      setState(() => _query = _searchCtrl.text.trim().toLowerCase());
    });

    // Realtime: reload when categories change from other members
    _realtimeSub = RealtimeSyncService.instance.onChange.listen((event) {
      if (event.table == 'groups' || event.table == 'group_members') {
        _loadGroups();
        _load();
        return;
      }
      if (event.table == 'categories') {
        _load();
      }
    });

    // Show first-time setup dialog if no categories exist for this account
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _checkAndShowSetupDialog(),
    );
  }

  @override
  void dispose() {
    _realtimeSub.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadGroups() async {
    final groups = await DBService.instance.getGroups();
    if (!mounted) return;
    setState(() {
      _groups = groups;
      final isGroupFilter =
          _accountFilter != 'all' && _accountFilter != 'global';
      if (isGroupFilter && !_groups.any((g) => g.id == _accountFilter)) {
        _accountFilter = 'all';
      }
    });
  }

  Future<void> _checkAndShowSetupDialog() async {
    // Check if user has any categories at all
    final allCategories = await DBService.instance.getCategories();

    if (allCategories.isEmpty) {
      if (mounted) {
        _showFirstTimeSetupDialog();
      }
    }
  }

  Future<void> _showFirstTimeSetupDialog() async {
    final result = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Atur Kategori', 'Set Up Categories')),
        content: Text(
          tr(
            'Belum ada kategori. Apakah Anda ingin membuat kategori otomatis atau membuat sendiri?',
            'No categories yet. Would you like to create default categories automatically or make your own?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('manual'),
            child: Text(tr('Buat Sendiri', 'Create Manually')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop('auto'),
            child: Text(tr('Buat Otomatis', 'Create Automatically')),
          ),
        ],
      ),
    );

    if (result == 'auto') {
      await _autoCreateCategories();
      _load();
    }
  }

  Future<void> _autoCreateCategories() async {
    // Create basic GLOBAL categories
    final now = DateTime.now();
    final basicCategories = [
      Category(
        id: _uuid.v4(),
        name: 'Belanja',
        type: 'expense',
        keywords: 'belanja,groceries,supermarket',
        scope: 'personal',
        createdAt: now,
      ),
      Category(
        id: _uuid.v4(),
        name: 'Transportasi',
        type: 'expense',
        keywords: 'transport,ojek,bensin,parkir',
        scope: 'personal',
        createdAt: now,
      ),
      Category(
        id: _uuid.v4(),
        name: 'Makan & Minum',
        type: 'expense',
        keywords: 'makan,minum,restoran,kafe',
        scope: 'personal',
        createdAt: now,
      ),
      Category(
        id: _uuid.v4(),
        name: 'Gaji',
        type: 'income',
        keywords: 'gaji,salary,tunjangan',
        scope: 'personal',
        createdAt: now,
      ),
      Category(
        id: _uuid.v4(),
        name: 'Bonus',
        type: 'income',
        keywords: 'bonus,insentif,komisi',
        scope: 'personal',
        createdAt: now,
      ),
      Category(
        id: _uuid.v4(),
        name: 'Tabungan',
        type: 'saving',
        keywords: 'tabung,tabungan,simpan',
        scope: 'personal',
        createdAt: now,
      ),
    ];

    for (final cat in basicCategories) {
      await DBService.instance.insertCategory(cat);
      RealtimeSyncService.instance.notifyLocalChange(
        table: 'categories',
        id: cat.id,
      );
    }

    await ParserService.instance.reloadCustomCategories();

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Kategori global otomatis berhasil dibuat',
              'Default categories created successfully',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _load() async {
    List<Category> rows;

    if (_accountFilter == 'all') {
      // Load all categories (personal + group categories)
      rows = await DBService.instance.getCategories(
        includePersonal: true,
        includeGroup: true,
      );
    } else if (_accountFilter == 'global') {
      // Load only personal categories (renamed from global)
      rows = await DBService.instance.getCategories(
        includePersonal: true,
        includeGroup: false,
      );
    } else {
      // Load categories for specific group
      rows = await DBService.instance.getCategories(
        groupId: _accountFilter,
        includePersonal: false,
        includeGroup: true,
      );
    }

    if (rows.isEmpty && _accountFilter == 'all') {
      // seed defaults when DB has no categories (upgrade path may have created table without seeds)
      await DBService.instance.insertCategory(
        Category(
          id: 'c_groceries',
          name: 'Groceries',
          type: 'expense',
          keywords: 'belanja,groceries,sebako',
          createdAt: DateTime.now(),
        ),
      );
      await DBService.instance.insertCategory(
        Category(
          id: 'c_salary',
          name: 'Gaji',
          type: 'income',
          keywords: 'gaji,tunjangan',
          createdAt: DateTime.now(),
        ),
      );
      await DBService.instance.insertCategory(
        Category(
          id: 'c_saving',
          name: 'Tabungan',
          type: 'saving',
          keywords: 'tabungan,tabung,simpan',
          createdAt: DateTime.now(),
        ),
      );
      await DBService.instance.insertCategory(
        Category(
          id: 'c_invest',
          name: 'Investasi',
          type: 'investment',
          keywords: 'investasi,saham,reksadana',
          createdAt: DateTime.now(),
        ),
      );
      await ParserService.instance.reloadCustomCategories();
      final refreshed = await DBService.instance.getCategories();
      setState(() => _cats = refreshed);
      return;
    }
    setState(() => _cats = rows);
    _tryStartTutorial();
  }

  Future<void> _tryStartTutorial() async {
    if (!mounted || _categoriesTourStarted) return;
    final showcaseCtx = _showcaseContext;
    if (showcaseCtx == null) return;
    final appTourDone = await TutorialService.instance
        .hasCompletedInteractiveAppTour();
    if (!appTourDone) return;
    final completed = await TutorialService.instance
        .hasCompletedCategoriesTutorial();
    if (completed || !mounted) return;
    _categoriesTourStarted = true;
    await Future<void>.delayed(const Duration(milliseconds: 250));
    if (!mounted || !showcaseCtx.mounted) return;
    ShowCaseWidget.of(showcaseCtx).startShowCase([
      _filterShowcaseKey,
      _searchShowcaseKey,
      _listShowcaseKey,
      _addShowcaseKey,
    ]);
  }

  Future<void> _showEditor({Category? c}) async {
    final nameCtrl = TextEditingController(text: c?.name ?? '');
    String typeVar = c?.type ?? 'expense';
    final kwCtrl = TextEditingController(text: c?.keywords ?? '');

    // Scope: default follows current filter so group categories don't end up as personal.
    final filterIsGroup = _accountFilter != 'all' && _accountFilter != 'global';
    String scopeVar = c?.scope ?? (filterIsGroup ? 'group' : 'personal');
    String? groupIdVar = c?.groupId ?? (filterIsGroup ? _accountFilter : null);

    // initial lightweight suggestions from DB (non-blocking)
    List<String> initialSuggestions = [];
    try {
      initialSuggestions = await DBService.instance.topTokensForCategory(
        c?.name,
        limit: 8,
      );
    } catch (_) {}

    if (!mounted) {
      nameCtrl.dispose();
      kwCtrl.dispose();
      return;
    }

    bool sheetActive = true;
    List<String> suggestionsLocal = List<String>.from(initialSuggestions);
    bool loading = false;
    Timer? debounce;
    final Map<String, List<String>> suggestionCache = {};
    int latestReq = 0;
    bool initialScheduled = false;
    String? nameError;

    ModalRoute<dynamic>? route;
    try {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        ),
        builder: (ctx) {
          route ??= ModalRoute.of(ctx);
          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: StatefulBuilder(
              builder: (ctx2, setStateDialog) {
                void safeSetStateDialog(VoidCallback fn) {
                  if (!sheetActive) return;
                  try {
                    setStateDialog(fn);
                  } catch (_) {
                    // ignore - sheet likely disposed
                  }
                }

                Future<void> computeSuggestions(
                  String nameText,
                  String typeKey,
                ) async {
                  final cacheKey = '${nameText.trim().toLowerCase()}|$typeKey';

                  if (suggestionCache.containsKey(cacheKey)) {
                    safeSetStateDialog(
                      () => suggestionsLocal = List<String>.from(
                        suggestionCache[cacheKey]!,
                      ),
                    );
                    return;
                  }

                  safeSetStateDialog(() => loading = true);
                  final int myReq = ++latestReq;
                  final temp = <String>[];
                  try {
                    try {
                      final dbTokens = await DBService.instance
                          .topTokensForCategory(nameText, limit: 8);
                      temp.addAll(dbTokens.where((t) => t.isNotEmpty));
                    } catch (e) {
                      debugPrint(
                        'computeSuggestions: topTokensForCategory failed: $e',
                      );
                    }

                    final baseName = nameText.trim();
                    if (baseName.isNotEmpty) {
                      final nameTokens = baseName
                          .toLowerCase()
                          .split(RegExp(r"[^a-z0-9]+"))
                          .where((s) => s.length >= 2)
                          .toList();
                      for (final t in nameTokens) {
                        if (!temp.contains(t)) temp.add(t);
                      }
                    }

                    try {
                      final builtinForType = BUILTIN_CATEGORIES.where(
                        (e) => e['type'] == typeKey,
                      );
                      for (final e in builtinForType) {
                        final kws = (e['keywords'] as List).cast<String>();
                        for (final k in kws) {
                          final low = k.toLowerCase().trim();
                          if (!temp.contains(low)) temp.add(low);
                        }
                      }
                    } catch (e) {
                      debugPrint(
                        'computeSuggestions: builtin keywords failed: $e',
                      );
                    }

                    try {
                      if (nameText.isNotEmpty) {
                        final preds = await FastTextService.instance.predict(
                          nameText,
                          k: 3,
                        );
                        for (final p in preds) {
                          final lbl = (p['label'] as String).toLowerCase();
                          if (!temp.contains(lbl)) temp.add(lbl);
                        }
                      }
                    } catch (e) {
                      debugPrint(
                        'computeSuggestions: fasttext predict failed: $e',
                      );
                    }

                    if (temp.length > 12) temp.removeRange(12, temp.length);

                    if (temp.isEmpty && initialSuggestions.isNotEmpty) {
                      temp.addAll(initialSuggestions);
                    }

                    suggestionCache[cacheKey] = List<String>.from(temp);
                    if (sheetActive && myReq == latestReq) {
                      safeSetStateDialog(() {
                        suggestionsLocal = List<String>.from(temp);
                      });
                    }
                  } catch (e, st) {
                    debugPrint('computeSuggestions: unexpected error $e\n$st');
                  } finally {
                    if (sheetActive && myReq == latestReq) {
                      safeSetStateDialog(() => loading = false);
                    }
                  }
                }

                void scheduleCompute(String nameText, String typeKey) {
                  debounce?.cancel();
                  debounce = Timer(
                    const Duration(milliseconds: 300),
                    () => computeSuggestions(nameText, typeKey),
                  );
                }

                if (!initialScheduled) {
                  initialScheduled = true;
                  scheduleCompute(nameCtrl.text, typeVar);
                }

                final dropdownScopeValue =
                    scopeVar == 'group' &&
                        groupIdVar != null &&
                        _groups.any((g) => g.id == groupIdVar)
                    ? groupIdVar!
                    : 'personal';

                return SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 16,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              c == null
                                  ? tr('Tambah Kategori', 'Add Category')
                                  : tr('Edit Kategori', 'Edit Category'),
                              style: Theme.of(context).textTheme.titleLarge,
                            ),
                            IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () => Navigator.of(ctx).pop(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: nameCtrl,
                          decoration: InputDecoration(
                            labelText: tr('Nama', 'Name'),
                            errorText: nameError,
                            border: const OutlineInputBorder(),
                          ),
                          onChanged: (v) {
                            if (nameError != null) {
                              safeSetStateDialog(() => nameError = null);
                            }
                            scheduleCompute(v, typeVar);
                          },
                        ),
                        const SizedBox(height: 12),
                        InputDecorator(
                          decoration: InputDecoration(
                            labelText: tr('Tipe', 'Type'),
                            border: const OutlineInputBorder(),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: SearchableDropdown<String>(
                              value: typeVar,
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
                              onChanged: (v) {
                                if (v == null) return;
                                setStateDialog(() => typeVar = v);
                                scheduleCompute(nameCtrl.text, v);
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        InputDecorator(
                          decoration: InputDecoration(
                            labelText: tr('Lingkup', 'Scope'),
                            border: const OutlineInputBorder(),
                          ),
                          child: DropdownButtonHideUnderline(
                            child: SearchableDropdown<String>(
                              value: dropdownScopeValue,
                              items: [
                                DropdownMenuItem(
                                  value: 'personal',
                                  child: Text(tr('👤 Pribadi', '👤 Personal')),
                                ),
                                ..._groups.map((group) {
                                  return DropdownMenuItem(
                                    value: group.id,
                                    child: Text('👥 ${group.name}'),
                                  );
                                }),
                              ],
                              onChanged: (v) {
                                if (v == null) return;
                                setStateDialog(() {
                                  scopeVar = v == 'personal'
                                      ? 'personal'
                                      : 'group';
                                  groupIdVar = v == 'personal' ? null : v;
                                });
                              },
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: kwCtrl,
                          maxLines: 2,
                          decoration: InputDecoration(
                            labelText: tr(
                              'Kata kunci (pisah koma)',
                              'Keywords (comma separated)',
                            ),
                            border: const OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 8),
                        if (loading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 8),
                            child: Center(
                              child: SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              ),
                            ),
                          ),
                        if (suggestionsLocal.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            tr('Saran kata kunci', 'Keyword suggestions'),
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: suggestionsLocal
                                .map(
                                  (s) => ActionChip(
                                    label: Text(
                                      s,
                                      style: const TextStyle(fontSize: 12),
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    materialTapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                    onPressed: () {
                                      final current = kwCtrl.text.trim();
                                      final parts = current.isEmpty
                                          ? <String>[]
                                          : current
                                                .split(',')
                                                .map((p) => p.trim())
                                                .where((p) => p.isNotEmpty)
                                                .toList();
                                      if (!parts.contains(s)) parts.add(s);
                                      kwCtrl.text = parts.join(', ');
                                    },
                                  ),
                                )
                                .toList(),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              OutlinedButton(
                                onPressed: () {
                                  kwCtrl.text = suggestionsLocal.join(', ');
                                },
                                child: Text(tr('Isi Otomatis', 'Auto-fill')),
                              ),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: () {
                                  final cur = kwCtrl.text.trim();
                                  kwCtrl.text = cur.isEmpty
                                      ? suggestionsLocal.join(', ')
                                      : '$cur, ${suggestionsLocal.join(', ')}';
                                },
                                child: Text(tr('Tambahkan Semua', 'Add All')),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                        ],
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton(
                                onPressed: () => Navigator.of(ctx).pop(),
                                child: Text(tr('Batal', 'Cancel')),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: ElevatedButton(
                                onPressed: () async {
                                  final trimmedName = nameCtrl.text.trim();
                                  if (trimmedName.isEmpty) {
                                    safeSetStateDialog(() {
                                      nameError = tr(
                                        'Nama kategori wajib diisi',
                                        'Category name is required',
                                      );
                                    });
                                    return;
                                  }
                                  final id = c?.id ?? _uuid.v4();
                                  final cat = Category(
                                    id: id,
                                    name: trimmedName,
                                    type: typeVar,
                                    keywords: kwCtrl.text.trim(),
                                    scope: scopeVar,
                                    groupId: scopeVar == 'group'
                                        ? groupIdVar
                                        : null,
                                    createdAt: c?.createdAt ?? DateTime.now(),
                                  );
                                  if (c == null) {
                                    await DBService.instance.insertCategory(
                                      cat,
                                    );
                                  } else {
                                    await DBService.instance.updateCategory(
                                      cat,
                                    );
                                  }
                                  RealtimeSyncService.instance
                                      .notifyLocalChange(
                                        table: 'categories',
                                        id: cat.id,
                                      );
                                  await ParserService.instance
                                      .reloadCustomCategories();
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                  _load();
                                },
                                child: Text(tr('Simpan', 'Save')),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          );
        },
      );
    } finally {
      sheetActive = false;
      debounce?.cancel();
      disposeAfterRoute(route, [nameCtrl, kwCtrl]);
    }
  }

  String _filterLabel() {
    if (_accountFilter == 'all') return tr('Semua kategori', 'All categories');
    if (_accountFilter == 'global') {
      return tr('Personal saja', 'Personal only');
    }
    for (final g in _groups) {
      if (g.id == _accountFilter) return g.name;
    }
    return tr('Grup', 'Group');
  }

  Future<void> _pickFilter() async {
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.layers_outlined),
              title: Text(tr('Semua kategori', 'All categories')),
              trailing: _accountFilter == 'all'
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(sheetContext, 'all'),
            ),
            ListTile(
              leading: const CoinVloIcon(
                CoinVloIconKind.person,
                inheritColor: true,
              ),
              title: Text(tr('Personal saja', 'Personal only')),
              trailing: _accountFilter == 'global'
                  ? const Icon(Icons.check)
                  : null,
              onTap: () => Navigator.pop(sheetContext, 'global'),
            ),
            ..._groups.map(
              (g) => ListTile(
                leading: Text(
                  g.icon ?? '👥',
                  style: const TextStyle(fontSize: 22),
                ),
                title: Text(g.name),
                trailing: _accountFilter == g.id
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(sheetContext, g.id),
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (picked != null && picked != _accountFilter) {
      setState(() => _accountFilter = picked);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _tryStartTutorial();
    });

    return ShowCaseWidget(
      onFinish: () async {
        await TutorialService.instance.markCategoriesTutorialCompleted();
      },
      builder: (showcaseContext) {
        _showcaseContext = showcaseContext;
        return Scaffold(
          appBar: AppBar(
            title: Text(
              widget.accountName != null
                  ? '${tr('Kategori', 'Categories')} - ${widget.accountName}'
                  : tr('Manajemen Kategori', 'Manage Categories'),
            ),
            actions: [
              if (_accountFilter != 'all' && _accountFilter != 'global')
                IconButton(
                  icon: const CoinVloIcon(
                    CoinVloIconKind.sparkles,
                    inheritColor: true,
                  ),
                  tooltip: tr(
                    'Generate kategori otomatis untuk grup ini',
                    'Auto-generate categories for this group',
                  ),
                  onPressed: () => _generateCategoriesForGroup(),
                ),
              HintIcon(
                title: tr('Tentang Kategori', 'About Categories'),
                message: tr(
                  'Kategori membantu Anda mengorganisir transaksi. '
                      'Anda bisa membuat kategori custom atau menggunakan kategori otomatis.\n\n'
                      '🌍 Kategori Global: Tersedia untuk semua dompet PERSONAL Anda.\n\n'
                      '👤 Kategori Spesifik Akun: Hanya untuk dompet tertentu.\n\n'
                      '👥 Kategori Grup: Khusus untuk dompet grup (TIDAK boleh global untuk menghindari konflik data antar member).\n\n'
                      'Gunakan kata kunci untuk membantu sistem mengenali transaksi secara otomatis.',
                  'Categories keep your transactions organized. '
                      'Create custom ones or auto-generate defaults.\n\n'
                      '👤 Personal Categories: Available across your personal wallet.\n\n'
                      '👥 Group Categories: Scoped to each shared group so members stay in sync.\n\n'
                      'Add keywords so chat & auto-parsing can recognize transactions automatically.',
                ),
              ),
            ],
          ),
          body: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8.0),
            child: Column(
              children: [
                // Account filter dropdown
                Showcase(
                  key: _filterShowcaseKey,
                  title: tr('Filter Kategori', 'Filter Categories'),
                  description: tr(
                    'Pilih kategori semua, personal, atau per grup agar tidak tercampur antar dompet.',
                    'Switch between all, personal, or per-group categories.',
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 8.0,
                    ),
                    child: FilterPill(
                      icon: _accountFilter == 'all'
                          ? Icons.layers_outlined
                          : _accountFilter == 'global'
                          ? Icons.person_outline
                          : Icons.groups_outlined,
                      label: _filterLabel(),
                      onTap: _pickFilter,
                    ),
                  ),
                ),
                Showcase(
                  key: _searchShowcaseKey,
                  title: tr('Cari Kategori', 'Search Categories'),
                  description: tr(
                    'Gunakan pencarian untuk menemukan kategori berdasarkan nama atau kata kunci parser.',
                    'Find categories by name or parser keywords.',
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: 8.0,
                    ),
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: InputDecoration(
                        hintText: tr(
                          'Cari kategori atau kata kunci...',
                          'Search categories or keywords...',
                        ),
                        prefixIcon: const CoinVloIcon(
                          CoinVloIconKind.search,
                          size: 20,
                          inheritColor: true,
                        ),
                        suffixIcon: _query.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  _searchCtrl.clear();
                                },
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Showcase(
                    key: _listShowcaseKey,
                    title: tr('Daftar Kategori', 'Category List'),
                    description: tr(
                      'Kategori dipisah per tipe transaksi. Edit/hapus kategori dari tiap kartu.',
                      'Categories are grouped by type. Tap to edit or delete.',
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      switchInCurve: Curves.easeOutQuart,
                      switchOutCurve: Curves.easeInQuart,
                      child: ListView(
                        key: ValueKey(_query),
                        padding: const EdgeInsets.only(bottom: 80),
                        children: [
                          _buildGroup('income', tr('Pendapatan', 'Income')),
                          _buildGroup('expense', tr('Pengeluaran', 'Expense')),
                          _buildGroup('saving', tr('Tabungan', 'Savings')),
                          _buildGroup(
                            'investment',
                            tr('Investasi', 'Investments'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          floatingActionButton: Showcase(
            key: _addShowcaseKey,
            title: tr('Tambah Kategori', 'Add Category'),
            description: tr(
              'Buat kategori baru lengkap dengan tipe, lingkup, dan kata kunci untuk auto-parser.',
              'Create a new category with type, scope, and parser keywords.',
            ),
            child: FloatingActionButton(
              onPressed: () => _showEditor(),
              child: const Icon(Icons.add),
            ),
          ),
        );
      },
    );
  }

  Future<void> _generateCategoriesForGroup() async {
    if (_accountFilter == 'all' || _accountFilter == 'global') {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Silakan pilih grup terlebih dahulu',
              'Please select a group first',
            ),
          ),
        ),
      );
      return;
    }

    bool dialogOpen = false;
    try {
      if (mounted) {
        dialogOpen = true;
        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Membuat Kategori...', 'Creating Categories...')),
            content: const SizedBox(
              height: 50,
              child: Center(child: CircularProgressIndicator()),
            ),
          ),
        );
      }

      await DBService.instance.generateCategoriesForGroup(_accountFilter);
      RealtimeSyncService.instance.notifyLocalChange(
        table: 'categories',
        id: _accountFilter,
      );

      await _load();

      if (mounted && dialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
        dialogOpen = false;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Kategori otomatis berhasil dibuat untuk grup ini!',
                'Default categories created for this group!',
              ),
            ),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        if (dialogOpen) {
          Navigator.of(context, rootNavigator: true).pop();
          dialogOpen = false;
        }
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Gagal membuat kategori: $e',
                'Failed to create categories: $e',
              ),
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    }
  }

  Future<void> _confirmDeleteCategory(Category c) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Hapus kategori?', 'Delete category?')),
        content: Text(
          tr(
            'Hapus kategori "${categoryLabel(c.name, type: c.type)}"? Transaksi yang sudah memakainya tidak dihapus.',
            'Delete "${categoryLabel(c.name, type: c.type)}"? Existing transactions using it will remain.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Batal', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            child: Text(tr('Hapus', 'Delete')),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await DBService.instance.deleteCategory(c.id);
    RealtimeSyncService.instance.notifyLocalChange(
      table: 'categories',
      id: c.id,
    );
    await ParserService.instance.reloadCustomCategories();
    _load();
  }

  Widget _buildGroup(String typeKey, String title) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final items = _cats.where((c) {
      if (c.type != typeKey) return false;
      if (_query.isEmpty) return true;
      final name = '${c.name} ${categoryLabel(c.name, type: c.type)}'
          .toLowerCase();
      final kws = c.keywords.toLowerCase();
      return name.contains(_query) || kws.contains(_query);
    }).toList();
    final f = context.finance;
    final accent = f.forType(typeKey);

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: AppCard(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: tt.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 6),
                Text(
                  '${items.length}',
                  style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  _query.isEmpty
                      ? tr('Belum ada kategori.', 'No categories yet.')
                      : tr('Tidak ada yang cocok.', 'No matching categories.'),
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              )
            else
              for (final c in items) _categoryRow(c),
          ],
        ),
      ),
    );
  }

  Widget _categoryRow(Category c) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final kw = c.keywords
        .split(',')
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    final shown = kw.take(4).join(', ');
    final more = kw.length > 4 ? ' +${kw.length - 4}' : '';

    String? groupName;
    if (c.scope != 'personal' && c.groupId != null) {
      for (final g in _groups) {
        if (g.id == c.groupId) groupName = g.name;
      }
    }

    return InkWell(
      onTap: () => _showEditor(c: c),
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            CategoryBadge(c.name, type: c.type, size: 38),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          categoryLabel(c.name, type: c.type),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: tt.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      if (groupName != null) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: cs.secondaryContainer,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            groupName,
                            style: tt.labelSmall?.copyWith(
                              color: cs.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (kw.isNotEmpty)
                    Text(
                      '$shown$more',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: tr('Hapus', 'Delete'),
              icon: CoinVloIcon(
                CoinVloIconKind.trash,
                color: cs.onSurfaceVariant,
              ),
              onPressed: () => _confirmDeleteCategory(c),
            ),
          ],
        ),
      ),
    );
  }
}

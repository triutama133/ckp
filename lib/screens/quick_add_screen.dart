import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'package:catatan_keuangan_pintar/core/theme/app_theme.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/home_widget_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/quick_reply_notification_service.dart';
import 'package:catatan_keuangan_pintar/services/smart_suggestions_service.dart';
import 'package:catatan_keuangan_pintar/services/theme_service.dart';

/// Saves one chat line (same parser as Chat) and reports what happened.
typedef QuickAddProcessor = Future<QuickReplyResult> Function(String text);

/// Removes transactions that were just saved.
typedef QuickAddUndo = Future<void> Function(List<String> ids);

/// The user's most repeated entries, for one-tap buttons.
typedef QuickAddHabits = Future<List<HabitQuickTemplate>> Function();

/// Where the popup sits in its life: typing, saving, or showing the outcome.
enum QuickAddPhase { editing, saving, result }

/// A small sheet over the home screen: type "kopi 20rb", press send, done.
/// It is opened by the Android widget through `QuickAddActivity`.
class QuickAddScreen extends StatefulWidget {
  const QuickAddScreen({
    super.key,
    required this.process,
    required this.undo,
    required this.loadHabits,
    required this.onClose,
    this.initialText,
    this.auto = false,
    this.autoCloseAfter = const Duration(seconds: 4),
  });

  final QuickAddProcessor process;
  final QuickAddUndo undo;
  final QuickAddHabits loadHabits;
  final VoidCallback onClose;

  /// Text to start with. With [auto] it is saved straight away (a habit button).
  final String? initialText;
  final bool auto;

  /// How long a saved result stays before the popup closes by itself.
  final Duration autoCloseAfter;

  @override
  State<QuickAddScreen> createState() => _QuickAddScreenState();
}

class _QuickAddScreenState extends State<QuickAddScreen> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.auto ? '' : widget.initialText ?? '',
  );
  final FocusNode _focus = FocusNode();
  QuickAddPhase _phase = QuickAddPhase.editing;
  QuickReplyResult? _result;
  bool _undone = false;
  List<HabitQuickTemplate> _habits = const [];
  Timer? _closeTimer;
  String _savingText = '';

  @override
  void initState() {
    super.initState();
    unawaited(_loadHabits());
    final text = widget.initialText?.trim() ?? '';
    if (widget.auto && text.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _submit(text));
    }
  }

  @override
  void dispose() {
    _closeTimer?.cancel();
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _loadHabits() async {
    try {
      final h = await widget.loadHabits();
      if (mounted) setState(() => _habits = h);
    } catch (_) {}
  }

  Future<void> _submit(String raw) async {
    final text = raw.trim();
    if (text.isEmpty || _phase == QuickAddPhase.saving) return;
    _closeTimer?.cancel();
    setState(() {
      _phase = QuickAddPhase.saving;
      _savingText = text;
      _undone = false;
    });
    QuickReplyResult result;
    try {
      result = await widget.process(text);
    } catch (_) {
      result = QuickReplyResult(
        replyText: tr(
          'Belum berhasil disimpan. Coba lagi.',
          'Could not save that. Please try again.',
        ),
      );
    }
    if (!mounted) return;
    setState(() {
      _result = result;
      _phase = QuickAddPhase.result;
    });
    // A saved entry is the end of the job; an answer to a question
    // ("saldo?") stays until the user is done reading.
    if (result.saved) {
      _closeTimer = Timer(widget.autoCloseAfter, widget.onClose);
    }
  }

  Future<void> _undo() async {
    final ids = _result?.savedIds ?? const <String>[];
    if (ids.isEmpty) return;
    _closeTimer?.cancel();
    try {
      await widget.undo(ids);
    } catch (_) {}
    if (!mounted) return;
    setState(() => _undone = true);
    _closeTimer = Timer(const Duration(milliseconds: 1400), widget.onClose);
  }

  void _addAnother() {
    _closeTimer?.cancel();
    _controller.clear();
    setState(() {
      _phase = QuickAddPhase.editing;
      _result = null;
      _undone = false;
    });
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: Colors.transparent,
      resizeToAvoidBottomInset: true,
      body: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onClose,
              child: ColoredBox(color: Colors.black.withValues(alpha: 0.45)),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Listener(
              // Touching the card means the user is still here.
              onPointerDown: (_) => _closeTimer?.cancel(),
              child: Material(
                color: cs.surface,
                elevation: 8,
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(24),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _header(cs),
                        const SizedBox(height: 10),
                        if (_phase == QuickAddPhase.result)
                          _resultBody(cs)
                        else
                          _editBody(cs),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _header(ColorScheme cs) {
    return Row(
      children: [
        Icon(Icons.bolt_rounded, color: cs.primary, size: 20),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            tr('Catat cepat', 'Quick add'),
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        IconButton(
          tooltip: tr('Tutup', 'Close'),
          visualDensity: VisualDensity.compact,
          onPressed: widget.onClose,
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }

  Widget _editBody(ColorScheme cs) {
    final saving = _phase == QuickAddPhase.saving;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          controller: _controller,
          focusNode: _focus,
          autofocus: !widget.auto,
          enabled: !saving,
          textInputAction: TextInputAction.send,
          textCapitalization: TextCapitalization.sentences,
          onSubmitted: _submit,
          decoration: InputDecoration(
            hintText: tr(
              'mis. makan siang 35rb, gaji 5jt, saldo?',
              'e.g. lunch 15, salary 3000, balance?',
            ),
            filled: true,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide.none,
            ),
            suffixIcon: saving
                ? const Padding(
                    padding: EdgeInsets.all(12),
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.4),
                    ),
                  )
                : IconButton(
                    tooltip: tr('Simpan', 'Save'),
                    onPressed: () => _submit(_controller.text),
                    icon: CoinVloIcon(CoinVloIconKind.send, color: cs.primary),
                  ),
          ),
        ),
        if (saving && _savingText.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            _savingText,
            style: Theme.of(
              context,
            ).textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
        ] else if (_habits.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            tr('Biasa kamu catat', 'Your usual entries'),
            style: Theme.of(
              context,
            ).textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final h in _habits)
                ActionChip(
                  avatar: const Icon(Icons.bolt_rounded, size: 16),
                  label: Text(h.label),
                  onPressed: () => _submit(h.chatPhrase),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _resultBody(ColorScheme cs) {
    final r = _result!;
    final ok = r.saved && !_undone;
    final text = _undone
        ? tr(
            '↩️ Dibatalkan. Transaksi dihapus.',
            '↩️ Undone. Transaction removed.',
          )
        : r.replyText;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              ok ? Icons.check_circle_rounded : Icons.info_outline_rounded,
              color: ok ? cs.primary : cs.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(text, style: Theme.of(context).textTheme.bodyLarge),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            if (r.savedIds.isNotEmpty && !_undone)
              TextButton.icon(
                onPressed: _undo,
                icon: const CoinVloIcon(
                  CoinVloIconKind.undo,
                  size: 18,
                  inheritColor: true,
                ),
                label: Text(tr('Urungkan', 'Undo')),
              ),
            if (!_undone)
              FilledButton.tonal(
                onPressed: _addAnother,
                child: Text(tr('Tambah lagi', 'Add another')),
              ),
          ],
        ),
      ],
    );
  }
}

/// Arguments the native popup was opened with.
class QuickAddLaunch {
  const QuickAddLaunch({this.text, this.auto = false});
  final String? text;
  final bool auto;
}

const MethodChannel _quickAddChannel = MethodChannel(
  'com.hanumapp.ckp/quick_add',
);

/// Entry point of `QuickAddActivity` (see `quickAddMain` in main.dart).
Future<void> runQuickAdd() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocaleService.instance.load();
  await ThemeService.instance.load();

  var launch = const QuickAddLaunch();
  try {
    final args = await _quickAddChannel.invokeMapMethod<String, dynamic>(
      'getArgs',
    );
    launch = QuickAddLaunch(
      text: args?['text'] as String?,
      auto: args?['auto'] == true,
    );
  } catch (_) {}

  runApp(_QuickAddApp(launch: launch));
}

Future<QuickReplyResult> _processAndRefreshWidget(String text) async {
  final result = await QuickReplyNotificationService.instance.processReplyText(
    text,
  );
  if (result.saved) {
    // The widget shows today's safe amount and the habit buttons.
    unawaited(HomeWidgetService.instance.refreshFromLedger());
  }
  return result;
}

class _QuickAddApp extends StatelessWidget {
  const _QuickAddApp({required this.launch});
  final QuickAddLaunch launch;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        ThemeService.instance.mode,
        LocaleService.instance.choice,
      ]),
      builder: (context, _) => MaterialApp(
        title: 'CoinVlo',
        debugShowCheckedModeBanner: false,
        locale: LocaleService.instance.materialLocale,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en', ''), Locale('id', '')],
        theme: AppTheme.lightTheme,
        darkTheme: AppTheme.darkTheme,
        themeMode: ThemeService.instance.mode.value,
        home: QuickAddScreen(
          initialText: launch.text,
          auto: launch.auto,
          process: _processAndRefreshWidget,
          undo: (ids) async {
            await QuickReplyNotificationService.instance.ensureBootstrapped();
            final messageIds =
                QuickReplyNotificationService.instance.lastTurnMessageIds;
            await DBService.instance.deleteTransactionsSoft(ids);
            // The typed line and the "Saved" card go too, so Chat does not
            // show an entry that no longer exists.
            for (final id in messageIds) {
              await DBService.instance.deleteMessage(id);
            }
            unawaited(HomeWidgetService.instance.refreshFromLedger());
          },
          loadHabits: () async {
            await QuickReplyNotificationService.instance.ensureBootstrapped();
            return SmartSuggestionsService.instance.loadHabitTemplates(
              groupId: ActiveSpace.instance.groupId.value,
              limit: 4,
            );
          },
          onClose: () => SystemNavigator.pop(),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../services/chat_text.dart';
import '../services/currency_service.dart';
import '../services/fx_service.dart';
import '../services/locale_service.dart';

/// Exchange rates for foreign amounts, against the main currency: see them,
/// type your own, or fetch today's.
class ExchangeRatesScreen extends StatefulWidget {
  const ExchangeRatesScreen({super.key, FxService? service})
    : _service = service;

  final FxService? _service;

  @override
  State<ExchangeRatesScreen> createState() => _ExchangeRatesScreenState();
}

class _ExchangeRatesScreenState extends State<ExchangeRatesScreen> {
  FxService get _fx => widget._service ?? FxService.instance;
  bool _refreshing = false;

  CurrencySpec get _main => CurrencyService.instance.spec.value;

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    final r = await _fx.refresh();
    if (!mounted) return;
    setState(() => _refreshing = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          r == FxRefresh.ok
              ? tr('Kurs diperbarui.', 'Rates refreshed.')
              : tr(
                  'Belum bisa memperbarui (tidak ada koneksi). Kurs yang ada tetap dipakai.',
                  'Could not refresh (no connection). The current rates stay.',
                ),
        ),
      ),
    );
  }

  String _sourceText(CurrencySpec c) {
    switch (_fx.sourceOf(c.code)) {
      case FxSource.manual:
        return tr('Kamu yang atur', 'Set by you');
      case FxSource.refreshed:
        final at = _fx.refreshedAt;
        return at == null
            ? tr('Dari internet', 'From the internet')
            : tr(
                'Diperbarui ${formatLocalizedDate(at, 'd MMM yyyy')}',
                'Refreshed ${formatLocalizedDate(at, 'd MMM yyyy')}',
              );
      case FxSource.builtIn:
        return tr(
          'Perkiraan awal: atur sendiri atau perbarui',
          'Rough guess: set your own or refresh',
        );
    }
  }

  Future<void> _edit(CurrencySpec c) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _RateDialog(currency: c, main: _main, fx: _fx),
    );
    if (saved == true && mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final others = [
      for (final c in CurrencySpec.supported)
        if (c.code != _main.code) c,
    ];
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Kurs mata uang', 'Exchange rates')),
        actions: [
          IconButton(
            tooltip: tr('Perbarui dari internet', 'Refresh from the internet'),
            onPressed: _refreshing ? null : _refresh,
            icon: _refreshing
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.sync_rounded),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr(
              'Tulis jumlah dengan mata uang lain di Chat ("kopi 5 usd"). Aku ubah ke ${_main.code} memakai kurs di bawah, dan nominal aslinya tersimpan di catatan. Mengubah kurs tidak mengubah catatan lama.',
              'Write an amount in another currency in Chat ("coffee 5 usd"). I convert it to ${_main.code} with the rates below and keep the original amount in the note. Changing a rate does not change old entries.',
            ),
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 12),
          for (final c in others)
            Builder(
              builder: (context) {
                final conv = _fx.convert(1, c.code, _main.code);
                return Card(
                  child: ListTile(
                    key: ValueKey('rate-${c.code}'),
                    title: Text(
                      conv == null ? c.code : fxRateText(conv),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text('${c.name} · ${_sourceText(c)}'),
                    trailing: const Icon(Icons.edit_outlined),
                    onTap: () => _edit(c),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// Asks for "1 USD = ?" in the main currency. Owns its text field, so the field
/// outlives the dialog's closing animation.
class _RateDialog extends StatefulWidget {
  const _RateDialog({
    required this.currency,
    required this.main,
    required this.fx,
  });

  final CurrencySpec currency;
  final CurrencySpec main;
  final FxService fx;

  @override
  State<_RateDialog> createState() => _RateDialogState();
}

class _RateDialogState extends State<_RateDialog> {
  late final TextEditingController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    final current = widget.fx.rate(widget.currency.code, widget.main.code) ?? 1;
    _controller = TextEditingController(
      text: current >= 100
          ? current.round().toString()
          : current.toStringAsFixed(4).replaceAll(RegExp(r'\.?0+$'), ''),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final v = parseFlexibleAmount(_controller.text);
    if (v == null || v <= 0) {
      setState(
        () => _error = tr(
          'Masukkan angka lebih dari 0',
          'Enter a number above 0',
        ),
      );
      return;
    }
    await widget.fx.setRate(widget.currency.code, v, widget.main.code);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('1 ${widget.currency.code} = ?'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(
          prefixText: widget.main.symbol,
          suffixText: widget.main.code,
          errorText: _error,
        ),
        onSubmitted: (_) => _save(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(tr('Batal', 'Cancel')),
        ),
        FilledButton(onPressed: _save, child: Text(tr('Simpan', 'Save'))),
      ],
    );
  }
}

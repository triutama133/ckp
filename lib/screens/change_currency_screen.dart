import 'package:flutter/material.dart';

import '../core/formatters.dart';
import '../services/currency_conversion_service.dart';
import '../services/currency_service.dart';
import '../services/fx_service.dart';
import '../services/locale_service.dart';

/// Changing the main currency: type the rate, see what happens to the balance,
/// then convert every personal amount. Pops `true` when the currency changed.
class ChangeCurrencyScreen extends StatefulWidget {
  const ChangeCurrencyScreen({
    super.key,
    required this.to,
    this.conversion,
    this.fx,
  });

  /// The currency being switched to.
  final String to;
  final CurrencyConversionService? conversion;
  final FxService? fx;

  @override
  State<ChangeCurrencyScreen> createState() => _ChangeCurrencyScreenState();
}

class _ChangeCurrencyScreenState extends State<ChangeCurrencyScreen> {
  late final CurrencyConversionService _conv =
      widget.conversion ?? CurrencyConversionService.instance;
  late final FxService _fx = widget.fx ?? FxService.instance;
  late final String _from = CurrencyService.instance.code;

  /// The rate is asked as "1 USD = ? IDR": the bigger currency first, the way
  /// people say it.
  late final String _big;
  late final String _small;
  final _controller = TextEditingController();
  ConversionPreview? _preview;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final toInFrom = _fx.rate(widget.to, _from) ?? 1;
    _big = toInFrom >= 1 ? widget.to : _from;
    _small = _big == widget.to ? _from : widget.to;
    final v = _fx.rate(_big, _small) ?? 1;
    _controller.text = v >= 100
        ? v.round().toString()
        : v.toStringAsFixed(4).replaceAll(RegExp(r'\.?0+$'), '');
    _refreshPreview();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  double? get _value {
    final v = parseFlexibleAmount(_controller.text);
    return (v == null || v <= 0) ? null : v;
  }

  /// What every amount is multiplied by.
  double? get _multiplier {
    final v = _value;
    if (v == null) return null;
    return _big == widget.to ? 1 / v : v;
  }

  Future<void> _refreshPreview() async {
    final m = _multiplier;
    if (m == null) {
      if (mounted) setState(() => _preview = null);
      return;
    }
    final p = await _conv.preview(m, widget.to);
    if (mounted) setState(() => _preview = p);
  }

  Future<void> _convert() async {
    final m = _multiplier;
    final v = _value;
    if (m == null || v == null) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // The rate typed here becomes the rate for this pair from now on.
      await _fx.setRate(_big, v, _small);
      await _conv.convert(from: _from, to: widget.to, multiplier: m);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = tr(
            'Gagal mengonversi. Tidak ada data yang berubah.',
            'The conversion failed. Nothing was changed.',
          );
        });
      }
    }
  }

  Future<void> _relabelOnly() async {
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Ganti tampilan saja?', 'Only change the symbol?')),
        content: Text(
          tr(
            'Angka tidak diubah: 50.000 tetap 50.000, hanya simbolnya yang berganti. Cocok jika mata uang sebelumnya salah dipilih.',
            'Numbers stay as they are: 50,000 stays 50,000, only the symbol changes. Use this if the previous currency was picked by mistake.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(tr('Batal', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(tr('Ganti tampilan', 'Change symbol')),
          ),
        ],
      ),
    );
    if (go != true) return;
    await CurrencyService.instance.setCurrency(widget.to);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final p = _preview;
    final toSpec = CurrencySpec.byCode(widget.to);
    final fromSpec = CurrencySpec.byCode(_from);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Ganti ke ${widget.to}', 'Switch to ${widget.to}')),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            tr(
              'Semua nominal di HP ini akan diubah ke ${widget.to} memakai kurs di bawah, jadi nilainya tetap sama.',
              'Every amount on this phone is converted to ${widget.to} with the rate below, so the value stays the same.',
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Text(
                '1 $_big =',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const ValueKey('rate-field'),
                  controller: _controller,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    suffixText: _small,
                    errorText: _value == null
                        ? tr(
                            'Masukkan angka lebih dari 0',
                            'Enter a number above 0',
                          )
                        : null,
                  ),
                  onChanged: (_) {
                    setState(() {});
                    _refreshPreview();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (p != null)
            Card(
              key: const ValueKey('conversion-preview'),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Total saldo', 'Total balance'),
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${formatCurrency(p.balanceBefore, currencyCode: _from)}  →  ${formatCurrency(p.balanceAfter, currencyCode: widget.to)}',
                      key: const ValueKey('balance-line'),
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      tr(
                        '${p.transactions} catatan dan ${p.accounts} akun ikut dikonversi. Data grup tidak berubah.',
                        '${p.transactions} ${p.transactions == 1 ? 'entry' : 'entries'} and ${p.accounts} ${p.accounts == 1 ? 'account' : 'accounts'} are converted. Group data does not change.',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          Text(
            tr(
              'Cadangan dibuat otomatis sebelum mengubah, dan kamu bisa mengurungkan selama 7 hari.${toSpec.decimalDigits > fromSpec.decimalDigits ? ' Nominal kecil dibulatkan ke sen.' : ''}',
              'A backup is made automatically first, and you can undo for 7 days.${toSpec.decimalDigits > fromSpec.decimalDigits ? ' Small amounts are rounded to cents.' : ''}',
            ),
            style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!, style: TextStyle(color: scheme.error)),
          ],
          const SizedBox(height: 20),
          FilledButton(
            key: const ValueKey('convert-button'),
            onPressed: (_busy || _value == null) ? null : _convert,
            child: _busy
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(tr('Konversi dan ganti', 'Convert and switch')),
          ),
          TextButton(
            onPressed: _busy ? null : _relabelOnly,
            child: Text(
              tr(
                'Ganti tampilan saja (tanpa konversi)',
                'Only change the symbol (no conversion)',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

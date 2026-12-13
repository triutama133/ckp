import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/app_lock_service.dart';

/// Six dots and a number pad. It calls [onCompleted] with the PIN once six
/// digits are typed, then empties itself so the next try starts clean.
class PinPad extends StatefulWidget {
  const PinPad({
    super.key,
    required this.onCompleted,
    this.error,
    this.enabled = true,
    this.extraKey,
  });

  final Future<void> Function(String pin) onCompleted;

  /// Shown in red under the dots.
  final String? error;

  /// False while waiting (too many wrong guesses): the keys do nothing.
  final bool enabled;

  /// Bottom-left key, for the fingerprint button. Empty when null.
  final Widget? extraKey;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _digits = '';
  bool _busy = false;

  Future<void> _add(String d) async {
    if (!widget.enabled ||
        _busy ||
        _digits.length >= AppLockService.pinLength) {
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _digits += d);
    if (_digits.length == AppLockService.pinLength) {
      _busy = true;
      final pin = _digits;
      await widget.onCompleted(pin);
      if (!mounted) return;
      setState(() {
        _digits = '';
        _busy = false;
      });
    }
  }

  void _back() {
    if (!widget.enabled || _busy || _digits.isEmpty) return;
    setState(() => _digits = _digits.substring(0, _digits.length - 1));
  }

  Widget _key(BuildContext context, String d) {
    return _PadButton(
      onTap: () => _add(d),
      child: Text(
        d,
        style: Theme.of(
          context,
        ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 0; i < AppLockService.pinLength; i++)
              Container(
                key: ValueKey('pin-dot-$i'),
                margin: const EdgeInsets.symmetric(horizontal: 8),
                width: 16,
                height: 16,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: i < _digits.length ? scheme.primary : null,
                  border: Border.all(
                    color: widget.error != null
                        ? scheme.error
                        : (i < _digits.length
                              ? scheme.primary
                              : scheme.outline),
                    width: 1.6,
                  ),
                ),
              ),
          ],
        ),
        SizedBox(
          height: 36,
          child: Center(
            child: widget.error == null
                ? null
                : Text(
                    widget.error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: scheme.error, fontSize: 13),
                  ),
          ),
        ),
        const SizedBox(height: 8),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [for (final d in row) _key(context, d)],
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _PadButton(plain: true, child: widget.extraKey),
              _key(context, '0'),
              _PadButton(
                key: const ValueKey('pin-backspace'),
                plain: true,
                onTap: _back,
                child: const Icon(Icons.backspace_outlined),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _PadButton extends StatelessWidget {
  const _PadButton({super.key, this.onTap, this.child, this.plain = false});

  final VoidCallback? onTap;
  final Widget? child;
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: SizedBox(
        width: 72,
        height: 72,
        child: child == null
            ? null
            : Material(
                color: plain ? Colors.transparent : scheme.surfaceContainerHigh,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  child: Center(child: child),
                ),
              ),
      ),
    );
  }
}

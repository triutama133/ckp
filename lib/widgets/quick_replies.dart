import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';

/// One tap-to-answer option shown above the chat input.
class QuickReply {
  final String label;
  final IconData? icon;
  final CoinVloIconKind? customIcon;

  /// The recommended answer: filled button.
  final bool primary;

  /// Irreversible or negative answer: error-colored outline.
  final bool destructive;
  final VoidCallback onTap;

  const QuickReply(
    this.label, {
    required this.onTap,
    this.icon,
    this.customIcon,
    this.primary = false,
    this.destructive = false,
  });
}

/// Horizontal row of [QuickReply] buttons that animates in and out.
class QuickReplyBar extends StatelessWidget {
  final List<QuickReply> replies;

  const QuickReplyBar({super.key, required this.replies});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return AnimatedSize(
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      alignment: Alignment.bottomCenter,
      child: replies.isEmpty
          ? const SizedBox(width: double.infinity)
          : Container(
              width: double.infinity,
              color: cs.surfaceContainer,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final r in replies)
                      Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: _button(context, r),
                      ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _button(BuildContext context, QuickReply r) {
    final cs = Theme.of(context).colorScheme;
    final label = Text(r.label);
    final Widget? icon = r.customIcon != null
        ? CoinVloIcon(
            r.customIcon!,
            size: 18,
            color: r.primary
                ? cs.onPrimary
                : (r.destructive ? cs.error : cs.primary),
          )
        : (r.icon == null ? null : Icon(r.icon, size: 18));
    const size = Size(0, 40);
    const padding = EdgeInsets.symmetric(horizontal: 16);

    if (r.primary) {
      final style = FilledButton.styleFrom(minimumSize: size, padding: padding);
      return icon == null
          ? FilledButton(onPressed: r.onTap, style: style, child: label)
          : FilledButton.icon(
              onPressed: r.onTap,
              style: style,
              icon: icon,
              label: label,
            );
    }
    final style = OutlinedButton.styleFrom(
      minimumSize: size,
      padding: padding,
      foregroundColor: r.destructive ? cs.error : null,
      side: r.destructive ? BorderSide(color: cs.error) : null,
    );
    return icon == null
        ? OutlinedButton(onPressed: r.onTap, style: style, child: label)
        : OutlinedButton.icon(
            onPressed: r.onTap,
            style: style,
            icon: icon,
            label: label,
          );
  }
}

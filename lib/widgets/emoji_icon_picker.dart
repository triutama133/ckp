import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

/// A row of preset emoji tiles ending in a "+" tile that opens a full emoji
/// picker, so any emoji can be used as an icon (accounts, goals).
///
/// A custom pick that is not one of the presets is shown as an extra
/// selected tile before the "+", so the user always sees what is chosen.
class EmojiIconGrid extends StatelessWidget {
  final List<String> presets;
  final String selected;
  final ValueChanged<String> onChanged;

  const EmojiIconGrid({
    super.key,
    required this.presets,
    required this.selected,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final shown = [...presets, if (!presets.contains(selected)) selected];

    Widget tile(Widget child, {bool isSelected = false, VoidCallback? onTap}) {
      return GestureDetector(
        onTap: onTap,
        child: Container(
          width: 50,
          height: 50,
          decoration: BoxDecoration(
            color: isSelected
                ? cs.primary.withValues(alpha: 0.14)
                : cs.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(8),
            border: isSelected ? Border.all(color: cs.primary, width: 2) : null,
          ),
          child: Center(child: child),
        ),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final icon in shown)
          tile(
            Text(icon, style: const TextStyle(fontSize: 24)),
            isSelected: icon == selected,
            onTap: () => onChanged(icon),
          ),
        tile(
          Icon(Icons.add_rounded, color: cs.primary),
          onTap: () async {
            final picked = await showEmojiPickerDialog(context);
            if (picked != null) onChanged(picked);
          },
        ),
      ],
    );
  }
}

/// First user-visible character (emoji with modifiers/ZWJ stay whole).
String? firstEmoji(String input) {
  final t = input.trim();
  if (t.isEmpty) return null;
  return t.characters.first;
}

Future<String?> showEmojiPickerDialog(BuildContext context) {
  return showDialog<String>(
    context: context,
    builder: (_) => const _EmojiPickerDialog(),
  );
}

class _EmojiPickerDialog extends StatefulWidget {
  const _EmojiPickerDialog();

  @override
  State<_EmojiPickerDialog> createState() => _EmojiPickerDialogState();
}

class _EmojiPickerDialogState extends State<_EmojiPickerDialog> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final typed = firstEmoji(_ctrl.text);
    return AlertDialog(
      title: Text(tr('Pilih Emoji', 'Pick an Emoji')),
      content: SizedBox(
        width: double.maxFinite,
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) {
                      if (typed != null) Navigator.pop(context, typed);
                    },
                    decoration: InputDecoration(
                      labelText: tr(
                        'Ketik / tempel emoji',
                        'Type / paste an emoji',
                      ),
                      helperText: tr(
                        'Atau pakai papan ketik emoji di HP',
                        'Or use your phone\'s emoji keyboard',
                      ),
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: typed == null
                      ? null
                      : () => Navigator.pop(context, typed),
                  child: Text(typed ?? tr('Pakai', 'Use')),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  for (final group in _emojiGroups) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 8, bottom: 4),
                      child: Text(
                        tr(group.$1, group.$2),
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Wrap(
                      children: [
                        for (final e in group.$3.characters)
                          InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () => Navigator.pop(context, e),
                            child: SizedBox(
                              width: 44,
                              height: 44,
                              child: Center(
                                child: Text(
                                  e,
                                  style: const TextStyle(fontSize: 26),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr('Batal', 'Cancel')),
        ),
      ],
    );
  }
}

// (Indonesian title, English title, emojis)
const List<(String, String, String)> _emojiGroups = [
  (
    'Uang & Belanja',
    'Money & Shopping',
    '💰💵💴💶💷💳🏦🪙💎🧾🛒🛍️🎁🏷️💸📈📉🏧🧮',
  ),
  (
    'Makanan & Minuman',
    'Food & Drink',
    '🍚🍜🍝🍕🍔🍟🌮🍣🍗🥗🍞🍳🥐🍰🍩🍦🍫🍎🍌🥑☕🍵🧋🥤🍺🍷',
  ),
  (
    'Rumah & Keluarga',
    'Home & Family',
    '🏠🏡🛏️🛋️🚿🔑💡🔌🧺🧹👨‍👩‍👧‍👦👶🐶🐱🌱🪴',
  ),
  ('Transportasi', 'Transport', '🚗🚕🚌🚆🚇✈️🚀🛵🏍️🚲⛽🚢🛫🧳🗺️⛰️🏖️'),
  (
    'Kesehatan & Belajar',
    'Health & Study',
    '🏥💊🩺🦷💪🧘🎓📚✏️🖥️💻📱🎧🎮🎬🎵🎨📷',
  ),
  ('Ibadah & Acara', 'Faith & Events', '🕌⛪🛕🕍🙏📿🕋💍🎂🎉🎊🎄🧧🌙⭐🌟✨'),
  (
    'Tujuan & Lainnya',
    'Goals & Other',
    '🎯🏆🥇🚩🔒🔔🛡️⚡🔥🌈☀️❄️🌍❤️💙💚💛🧡💜🖤🤍',
  ),
];

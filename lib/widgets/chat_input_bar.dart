import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';

/// The bar at the bottom of Chat: voice, scan, the text field and Send.
/// It owns no logic: the screen decides what voice, a scan choice
/// ('camera', 'gallery' or 'csv') and a sent line actually do.
class ChatInputBar extends StatelessWidget {
  final TextEditingController controller;
  final ScrollController scrollController;
  final bool isListening;

  /// True when a Group is selected; [groupName] then names it in the hint.
  final bool inGroup;
  final String? groupName;
  final VoidCallback onVoice;
  final void Function(String choice) onScanChoice;
  final Future<void> Function(String text) onSend;

  const ChatInputBar({
    super.key,
    required this.controller,
    required this.scrollController,
    required this.isListening,
    required this.inGroup,
    required this.groupName,
    required this.onVoice,
    required this.onScanChoice,
    required this.onSend,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surfaceContainer,
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.all(8),
        child: Row(
          children: [
            // Voice button
            IconButton(
              icon: CoinVloIcon(
                CoinVloIconKind.mic,
                size: 22,
                color: isListening
                    ? Theme.of(context).colorScheme.error
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              tooltip: isListening
                  ? tr('Selesai bicara', 'Finish speaking')
                  : tr('Input suara', 'Voice input'),
              onPressed: onVoice,
            ),

            // OCR / Receipt scan button
            IconButton(
              icon: CoinVloIcon(
                CoinVloIconKind.scan,
                size: 22,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
              tooltip: tr('Scan struk', 'Scan receipt'),
              onPressed: () async {
                final choice = await showModalBottomSheet<String>(
                  context: context,
                  builder: (ctx) => SafeArea(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        ListTile(
                          leading: const CoinVloIcon(
                            CoinVloIconKind.scan,
                            size: 22,
                          ),
                          title: Text(
                            tr('Scan dari Kamera', 'Scan from Camera'),
                          ),
                          onTap: () => Navigator.pop(ctx, 'camera'),
                        ),
                        ListTile(
                          leading: const CoinVloIcon(
                            CoinVloIconKind.scan,
                            size: 22,
                          ),
                          title: Text(
                            tr('Ambil dari Galeri', 'Pick from Gallery'),
                          ),
                          onTap: () => Navigator.pop(ctx, 'gallery'),
                        ),
                        ListTile(
                          leading: const CoinVloIcon(
                            CoinVloIconKind.csv,
                            size: 22,
                          ),
                          title: Text(
                            tr(
                              'Impor Mutasi Bank (CSV)',
                              'Import Statement (CSV)',
                            ),
                          ),
                          onTap: () => Navigator.pop(ctx, 'csv'),
                        ),
                      ],
                    ),
                  ),
                );

                if (choice == null || !context.mounted) return;
                onScanChoice(choice);
              },
            ),

            // Text input
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 4),
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: TextField(
                  controller: controller,
                  scrollController: scrollController,
                  decoration: InputDecoration(
                    hintText: isListening
                        ? tr('Mendengarkan…', 'Listening…')
                        : !inGroup
                        ? tr('Contoh: makan siang 35rb', 'Example: lunch 15')
                        : tr(
                            'Catat ke ${groupName ?? 'grup'}: makan siang 35rb',
                            'Record to ${groupName ?? 'group'}: lunch 15',
                          ),
                    border: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  maxLines: null,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (text) async {
                    final trimmed = text.trim();
                    controller.clear();
                    await onSend(trimmed);
                  },
                ),
              ),
            ),

            // Send button
            Container(
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.primary,
                shape: BoxShape.circle,
              ),
              child: IconButton(
                icon: CoinVloIcon(
                  CoinVloIconKind.send,
                  size: 20,
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
                tooltip: tr('Kirim', 'Send'),
                onPressed: () async {
                  final text = controller.text.trim();
                  if (text.isEmpty) return;
                  controller.clear();
                  await onSend(text);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

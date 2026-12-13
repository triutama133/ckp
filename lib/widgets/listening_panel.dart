import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Shown above the chat input while the microphone is open, so it is
/// unmistakable that the app is listening: a pulsing mic that grows with the
/// sound, live level bars, the words heard so far, and Selesai / Batal.
class ListeningPanel extends StatefulWidget {
  /// Microphone level, 0..1.
  final ValueListenable<double> level;

  /// Words recognized so far.
  final ValueListenable<String> transcript;
  final VoidCallback onFinish;
  final VoidCallback onCancel;

  const ListeningPanel({
    super.key,
    required this.level,
    required this.transcript,
    required this.onFinish,
    required this.onCancel,
  });

  @override
  State<ListeningPanel> createState() => _ListeningPanelState();
}

class _ListeningPanelState extends State<ListeningPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    return Semantics(
      liveRegion: true,
      label: tr('Sedang mendengarkan', 'Listening'),
      child: Container(
        width: double.infinity,
        color: cs.surfaceContainer,
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
        child: Row(
          children: [
            _PulsingMic(pulse: _pulse, level: widget.level),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Text(
                        tr('Mendengarkan…', 'Listening…'),
                        style: tt.labelLarge?.copyWith(
                          color: cs.error,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(width: 10),
                      _LevelBars(level: widget.level, color: cs.error),
                    ],
                  ),
                  const SizedBox(height: 4),
                  ValueListenableBuilder<String>(
                    valueListenable: widget.transcript,
                    builder: (context, text, _) {
                      final empty = text.trim().isEmpty;
                      return Text(
                        empty
                            ? 'Bicara sekarang, mis. “makan siang 35 ribu”'
                            : text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: empty
                            ? tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)
                            : tt.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                      );
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton(
                  onPressed: widget.onFinish,
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(88, 36),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                  child: Text(tr('Selesai', 'Done')),
                ),
                TextButton(
                  onPressed: widget.onCancel,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(88, 32),
                    padding: EdgeInsets.zero,
                  ),
                  child: Text(tr('Batal', 'Cancel')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _PulsingMic extends StatelessWidget {
  final Animation<double> pulse;
  final ValueListenable<double> level;

  const _PulsingMic({required this.pulse, required this.level});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      width: 72,
      height: 72,
      child: AnimatedBuilder(
        animation: Listenable.merge([pulse, level]),
        builder: (context, _) {
          // A slow idle pulse so it never looks frozen, plus a ring that
          // follows how loud the voice is.
          final ring = 46 + 8 * pulse.value + 20 * level.value;
          return Stack(
            alignment: Alignment.center,
            children: [
              Container(
                width: ring,
                height: ring,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.error.withValues(alpha: 0.14),
                ),
              ),
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.error,
                ),
                child: CoinVloIcon(
                  CoinVloIconKind.mic,
                  color: cs.onError,
                  size: 24,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _LevelBars extends StatelessWidget {
  final ValueListenable<double> level;
  final Color color;

  const _LevelBars({required this.level, required this.color});

  static const _weights = [0.5, 0.85, 1.0, 0.85, 0.5];

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<double>(
      valueListenable: level,
      builder: (context, value, _) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            for (final w in _weights)
              AnimatedContainer(
                duration: const Duration(milliseconds: 90),
                margin: const EdgeInsets.only(right: 3),
                width: 3.5,
                height: 5 + 15 * value * w,
                decoration: BoxDecoration(
                  color: color,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
          ],
        );
      },
    );
  }
}

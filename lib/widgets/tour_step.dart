import 'package:flutter/material.dart';
import 'package:showcaseview/showcaseview.dart';

import 'package:catatan_keuangan_pintar/services/locale_service.dart';

/// One step of the first-run tour: a spotlight on [child] with a small card
/// that always offers a way out ("Skip") and shows where you are (2/4).
class TourStep extends StatelessWidget {
  final GlobalKey showcaseKey;
  final int index; // 1-based
  final int total;
  final String title;
  final String description;
  final VoidCallback onNext;
  final VoidCallback onSkip;
  final Widget child;

  const TourStep({
    super.key,
    required this.showcaseKey,
    required this.index,
    required this.total,
    required this.title,
    required this.description,
    required this.onNext,
    required this.onSkip,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final width = (MediaQuery.sizeOf(context).width - 48).clamp(220.0, 320.0);
    return Showcase.withWidget(
      key: showcaseKey,
      width: width,
      height: 168,
      targetShapeBorder: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
      ),
      targetPadding: const EdgeInsets.all(4),
      disableMovingAnimation: true,
      container: _TourCard(
        width: width,
        index: index,
        total: total,
        title: title,
        description: description,
        onNext: onNext,
        onSkip: onSkip,
      ),
      child: child,
    );
  }
}

class _TourCard extends StatelessWidget {
  final double width;
  final int index;
  final int total;
  final String title;
  final String description;
  final VoidCallback onNext;
  final VoidCallback onSkip;

  const _TourCard({
    required this.width,
    required this.index,
    required this.total,
    required this.title,
    required this.description,
    required this.onNext,
    required this.onSkip,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final isLast = index >= total;
    return Material(
      color: cs.surface,
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        width: width,
        height: 168,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: Text(
                  description,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
              Row(
                children: [
                  Text(
                    '$index/$total',
                    style: tt.labelMedium?.copyWith(color: cs.outline),
                  ),
                  const Spacer(),
                  if (!isLast)
                    TextButton(
                      onPressed: onSkip,
                      child: Text(tr('Lewati', 'Skip')),
                    ),
                  FilledButton(
                    onPressed: isLast ? onSkip : onNext,
                    child: Text(
                      isLast ? tr('Selesai', 'Done') : tr('Lanjut', 'Next'),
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

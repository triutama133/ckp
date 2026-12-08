import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/feature_visibility.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/menu_catalog.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

/// The big-icon card at the top of Beranda: the person's favourite actions plus
/// a last "Lainnya" tile that opens the Menu page.
class QuickTiles extends StatelessWidget {
  /// Called with a [MenuItem.id], or [moreTileId] for the last tile.
  final void Function(String id) onOpen;

  /// Whether the last "Lainnya" tile is shown (hidden on the Menu page itself).
  final bool showMore;

  const QuickTiles({super.key, required this.onOpen, this.showMore = true});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        MenuFavorites.instance.ids,
        FeatureVisibility.instance.enabled,
      ]),
      builder: (context, _) {
        final items = [
          for (final id in MenuFavorites.instance.ids.value)
            if (menuItemById(id) != null && FeatureVisibility.instance.isOn(id))
              menuItemById(id)!,
        ];
        return AppCard(
          padding: const EdgeInsets.fromLTRB(8, 14, 8, 8),
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            childAspectRatio: 0.95,
            children: [
              for (final m in items)
                QuickTile(
                  key: ValueKey('tile-${m.id}'),
                  icon: m.icon,
                  color: m.color,
                  label: m.localizedTile,
                  onTap: () => onOpen(m.id),
                ),
              if (showMore)
                QuickTile(
                  key: const ValueKey('tile-more'),
                  icon: Icons.grid_view_rounded,
                  color: Theme.of(context).colorScheme.primary,
                  label: tr('Lainnya', 'More'),
                  onTap: () => onOpen(moreTileId),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// One big, easy-to-hit icon with a short name under it.
class QuickTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  const QuickTile({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 58,
                height: 58,
                decoration: BoxDecoration(
                  // Soft top-to-bottom gradient and a tinted shadow make each
                  // tile feel like a small coin; the white icon stays crisp.
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color.lerp(color, Colors.white, 0.18)!, color],
                  ),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: 0.30),
                      blurRadius: 10,
                      offset: const Offset(0, 4),
                    ),
                  ],
                ),
                child: Icon(icon, color: Colors.white, size: 29),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: tt.labelLarge?.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

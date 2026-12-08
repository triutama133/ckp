import 'package:flutter/material.dart';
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
    return ValueListenableBuilder<List<String>>(
      valueListenable: MenuFavorites.instance.ids,
      builder: (context, ids, _) {
        final items = [
          for (final id in ids)
            if (menuItemById(id) != null) menuItemById(id)!,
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
                  label: m.tile,
                  onTap: () => onOpen(m.id),
                ),
              if (showMore)
                QuickTile(
                  key: const ValueKey('tile-more'),
                  icon: Icons.grid_view_rounded,
                  color: Theme.of(context).colorScheme.primary,
                  label: 'Lainnya',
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
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Icon(icon, color: color, size: 30),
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

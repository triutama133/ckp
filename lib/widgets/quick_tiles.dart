import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/feature_visibility.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/menu_catalog.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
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
          padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
          // Four across, with a fixed row height: compact, and the icons line
          // up even when one label wraps to two lines.
          child: GridView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 4,
              mainAxisExtent: 84,
            ),
            children: [
              for (final m in items)
                QuickTile(
                  key: ValueKey('tile-${m.id}'),
                  icon: m.icon,
                  customIcon: m.customIcon,
                  color: m.color,
                  label: m.localizedTile,
                  onTap: () => onOpen(m.id),
                ),
              if (showMore)
                QuickTile(
                  key: const ValueKey('tile-more'),
                  icon: Icons.grid_view_rounded,
                  customIcon: CoinVloIconKind.menu,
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
  final CoinVloIconKind? customIcon;
  final Color color;
  final String label;
  final VoidCallback onTap;

  const QuickTile({
    super.key,
    required this.icon,
    this.customIcon,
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
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.start,
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  // Soft top-to-bottom gradient and a tinted shadow make each
                  // tile feel like a small coin; the white icon stays crisp.
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Color.lerp(color, Colors.white, 0.18)!, color],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: color.withValues(alpha: 0.28),
                      blurRadius: 6,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
                child: customIcon != null
                    ? Center(
                        child: CoinVloIcon(
                          customIcon!,
                          color: Colors.white,
                          accentColor: Colors.white.withValues(alpha: 0.92),
                          size: 25,
                        ),
                      )
                    : Icon(icon, color: Colors.white, size: 24),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 2,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: tt.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  fontSize: 11.5,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

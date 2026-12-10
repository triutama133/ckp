import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';
import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';

/// Disposes modal/dialog controllers only after [route]'s exit transition
/// finishes, avoiding "TextEditingController was used after being disposed".
void disposeAfterRoute(
  ModalRoute<dynamic>? route,
  List<ChangeNotifier> disposables,
) {
  void run() {
    for (final d in disposables) {
      d.dispose();
    }
  }

  if (route != null) {
    route.completed.whenComplete(run);
  } else {
    run();
  }
}

/// Shared building blocks for a consistent, theme-aware look.
/// Prefer these over hand-built Containers with white fills and shadows.

/// Flat surface card: no shadow, soft tonal fill, 16px radius.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final Color? color;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.onTap,
    this.onLongPress,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: color ?? cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Section title with an optional trailing action ("Lihat semua").
class SectionHeader extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback? onAction;

  const SectionHeader(this.title, {super.key, this.actionLabel, this.onAction});

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (actionLabel != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                minimumSize: const Size(0, 36),
              ),
              child: Text(actionLabel!),
            ),
        ],
      ),
    );
  }
}

/// Rupiah amount with tabular figures so columns line up.
class MoneyText extends StatelessWidget {
  final num amount;
  final TextStyle? style;
  final Color? color;
  final bool signed;

  /// Currency the amount was recorded in. Leave null for the app currency.
  final String? currencyCode;

  const MoneyText(
    this.amount, {
    super.key,
    this.style,
    this.color,
    this.signed = false,
    this.currencyCode,
  });

  @override
  Widget build(BuildContext context) {
    final base = style ?? Theme.of(context).textTheme.bodyLarge;
    final text = signed && amount > 0
        ? '+${formatCurrency(amount, currencyCode: currencyCode)}'
        : formatCurrency(amount, currencyCode: currencyCode);
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: base?.copyWith(
        color: color,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

/// Small round icon badge used in list rows and stat tiles.
class IconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final double size;

  const IconBadge(this.icon, {super.key, required this.color, this.size = 40});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size / 3),
      ),
      child: Icon(icon, color: color, size: size * 0.5),
    );
  }
}

/// Tinted soft-rounded badge displaying a custom [CoinVloIcon].
class CoinVloBadge extends StatelessWidget {
  final CoinVloIconKind kind;
  final Color color;
  final double size;
  final Color? accentColor;

  const CoinVloBadge(
    this.kind, {
    super.key,
    required this.color,
    this.size = 40,
    this.accentColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size / 3),
      ),
      alignment: Alignment.center,
      child: CoinVloIcon(
        kind,
        color: color,
        accentColor: accentColor,
        size: size * 0.56,
      ),
    );
  }
}

/// Compact stat: icon, label and amount.
class StatTile extends StatelessWidget {
  final IconData icon;
  final String label;
  final num amount;
  final Color color;
  final String? caption;
  final VoidCallback? onTap;

  const StatTile({
    super.key,
    required this.icon,
    required this.label,
    required this.amount,
    required this.color,
    this.caption,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return AppCard(
      onTap: onTap,
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBadge(icon, color: color, size: 32),
          const SizedBox(height: 10),
          Text(
            label,
            style: tt.labelMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 2),
          MoneyText(
            amount,
            style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          if (caption != null)
            Text(
              caption!,
              style: tt.bodySmall,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
        ],
      ),
    );
  }
}

/// Friendly empty state with an optional call to action.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final CoinVloIconKind? customIcon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  const EmptyState({
    super.key,
    required this.icon,
    this.customIcon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            customIcon != null
                ? CoinVloBadge(customIcon!, color: cs.primary, size: 64)
                : IconBadge(icon, color: cs.primary, size: 64),
            const SizedBox(height: 16),
            Text(title, style: tt.titleMedium, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                textAlign: TextAlign.center,
              ),
            ],
            if (actionLabel != null) ...[
              const SizedBox(height: 20),
              FilledButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Shimmering placeholder block for loading states (instead of spinners).
class Skeleton extends StatelessWidget {
  final double height;
  final double? width;
  final double radius;

  const Skeleton({
    super.key,
    required this.height,
    this.width,
    this.radius = 16,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Shimmer.fromColors(
      baseColor: cs.surfaceContainerHigh,
      highlightColor: cs.surfaceContainerLowest,
      child: Container(
        height: height,
        width: width,
        decoration: BoxDecoration(
          color: cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}

/// Parses `#RRGGBB`; returns [fallback] for null or malformed values.
Color colorFromHex(String? hex, Color fallback) {
  if (hex == null || !RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(hex)) {
    return fallback;
  }
  return Color(int.parse(hex.substring(1), radix: 16) + 0xFF000000);
}

/// Compact tappable pill used for scope/period filters (icon, label, chevron).
class FilterPill extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  const FilterPill({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 18, color: cs.onSurfaceVariant),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ),
              if (onTap != null)
                Icon(Icons.expand_more, size: 18, color: cs.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}

/// CoinVlo brand mark backed by the generated app icon assets.
///
/// Use [CoinVloLogo] for the rounded square app icon or [CoinVloLogo.mark]
/// for the backgroundless floating emblem (automatically adapts to dark/light).
class CoinVloLogo extends StatelessWidget {
  final double size;
  final bool backgroundless;
  final bool onBrandGradient;

  const CoinVloLogo({
    super.key,
    this.size = 84,
    this.backgroundless = false,
    this.onBrandGradient = false,
  });

  const CoinVloLogo.mark({
    super.key,
    this.size = 112,
    this.onBrandGradient = false,
  }) : backgroundless = true;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (backgroundless) {
      final asset = (onBrandGradient || isDark)
          ? 'assets/icon/app_icon_transparent.png'
          : 'assets/icon/app_icon_colored.png';
      return Image.asset(
        asset,
        width: size,
        height: size,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => Icon(
          Icons.account_balance_wallet_rounded,
          size: size * 0.65,
          color: onBrandGradient ? Colors.white : cs.primary,
        ),
      );
    }

    final radius = size * 0.24;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.16),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: Image.asset(
          'assets/icon/app_icon.png',
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => Container(
            color: cs.primaryContainer,
            alignment: Alignment.center,
            child: Icon(
              Icons.account_balance_wallet_rounded,
              size: size * 0.55,
              color: cs.primary,
            ),
          ),
        ),
      ),
    );
  }
}

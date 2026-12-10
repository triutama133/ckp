import 'package:flutter/material.dart';

import 'package:catatan_keuangan_pintar/services/category_catalog.dart';

/// Rounded tinted tile with the category's icon. Built-in categories get their
/// own icon + colour; custom ones get a neutral label icon in the colour of
/// their type, so every row in the app can show one.
class CategoryBadge extends StatelessWidget {
  final String? name;
  final String? type;
  final double size;
  final Color? colorOverride;

  const CategoryBadge(
    this.name, {
    super.key,
    this.type,
    this.size = 40,
    this.colorOverride,
  });

  @override
  Widget build(BuildContext context) {
    final color = colorOverride ?? CategoryCatalog.colorFor(name, type: type);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size / 3),
      ),
      alignment: Alignment.center,
      child: Icon(
        CategoryCatalog.iconFor(name, type: type),
        color: color,
        size: size * 0.55,
      ),
    );
  }
}

/// Localised label for a stored category name (custom names unchanged).
String categoryLabel(String? name, {String? type}) =>
    CategoryCatalog.displayName(name, type: type);

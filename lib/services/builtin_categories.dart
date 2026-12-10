// ignore_for_file: non_constant_identifier_names
import 'package:catatan_keuangan_pintar/services/category_catalog.dart';

/// Built-in category definitions used by the parser and DB seeding.
/// Derived from [CategoryCatalog] so there is one source of truth (names in
/// both languages, icons, colours and keywords live there).
final List<Map<String, Object>> BUILTIN_CATEGORIES = [
  for (final d in CategoryCatalog.all)
    {'keywords': d.keywords, 'category': d.stored, 'type': d.type},
];

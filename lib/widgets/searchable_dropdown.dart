import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:flutter/material.dart';

import 'package:catatan_keuangan_pintar/services/locale_service.dart';

/// Drop-in replacement for [DropdownButtonFormField] / [DropdownButton] that
/// opens a bottom sheet with a search box, so long lists (accounts,
/// categories, goals, days of the month…) are quick to scan.
///
/// Lists of [searchFrom] items or fewer (frequency, type…) skip the search box
/// and just list the choices.
///
/// Pass [decoration] for the boxed form-field look; leave it null for the
/// compact in-row look of a plain [DropdownButton].
class SearchableDropdown<T> extends FormField<T> {
  SearchableDropdown({
    super.key,
    T? value,
    T? initialValue,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?>? onChanged,
    InputDecoration? decoration,
    super.validator,
    super.autovalidateMode,
    Widget? hint,
    String? sheetTitle,
    int searchFrom = 5,
    bool isExpanded = true,
    super.enabled = true,
  }) : super(
         initialValue: value ?? initialValue,
         builder: (field) {
           final state = field as _SearchableDropdownState<T>;
           final current = state.value;
           DropdownMenuItem<T>? selected;
           for (final it in items) {
             if (it.value == current) {
               selected = it;
               break;
             }
           }
           final enabledNow = enabled && onChanged != null && items.isNotEmpty;

           Future<void> open() async {
             final picked = await _showPicker<T>(
               field.context,
               title:
                   sheetTitle ?? decoration?.labelText ?? tr('Pilih', 'Choose'),
               items: items,
               current: current,
               withSearch: items.length >= searchFrom,
             );
             if (picked == null) return; // dismissed without choosing
             field.didChange(picked.value);
             onChanged?.call(picked.value);
           }

           final cs = Theme.of(field.context).colorScheme;
           final shown = selected != null
               ? DefaultTextStyle.merge(
                   style: TextStyle(color: enabledNow ? null : cs.outline),
                   child: selected.child,
                 )
               : (hint ?? const SizedBox.shrink());

           final body = Row(
             children: [
               Expanded(child: shown),
               Icon(
                 Icons.arrow_drop_down,
                 color: enabledNow ? cs.onSurfaceVariant : cs.outline,
               ),
             ],
           );

           if (decoration == null) {
             return InkWell(
               onTap: enabledNow ? open : null,
               child: Padding(
                 padding: const EdgeInsets.symmetric(vertical: 8),
                 child: body,
               ),
             );
           }
           return InkWell(
             borderRadius: BorderRadius.circular(12),
             onTap: enabledNow ? open : null,
             child: InputDecorator(
               decoration: decoration.copyWith(errorText: field.errorText),
               isEmpty: selected == null && hint == null,
               child: body,
             ),
           );
         },
       );

  @override
  FormFieldState<T> createState() => _SearchableDropdownState<T>();
}

class _SearchableDropdownState<T> extends FormFieldState<T> {
  @override
  void didUpdateWidget(covariant SearchableDropdown<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Callers keep their own state and pass the new value back in.
    final next = (widget as SearchableDropdown<T>).initialValue;
    if (next != value) setValue(next);
  }
}

class _Picked<T> {
  final T? value;
  const _Picked(this.value);
}

Future<_Picked<T>?> _showPicker<T>(
  BuildContext context, {
  required String title,
  required List<DropdownMenuItem<T>> items,
  required T? current,
  required bool withSearch,
}) {
  return showModalBottomSheet<_Picked<T>>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (ctx) => _PickerSheet<T>(
      title: title,
      items: items,
      current: current,
      withSearch: withSearch,
    ),
  );
}

class _PickerSheet<T> extends StatefulWidget {
  final String title;
  final List<DropdownMenuItem<T>> items;
  final T? current;
  final bool withSearch;

  const _PickerSheet({
    required this.title,
    required this.items,
    required this.current,
    required this.withSearch,
  });

  @override
  State<_PickerSheet<T>> createState() => _PickerSheetState<T>();
}

class _PickerSheetState<T> extends State<_PickerSheet<T>> {
  final _search = TextEditingController();
  String _q = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final q = _q.trim().toLowerCase();
    final shown = q.isEmpty
        ? widget.items
        : widget.items
              .where((it) => widgetText(it.child).toLowerCase().contains(q))
              .toList();
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.75;

    return Padding(
      padding: EdgeInsets.only(bottom: bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.title,
                  style: tt.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            if (widget.withSearch)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: TextField(
                  controller: _search,
                  autofocus: false,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: tr('Cari…', 'Search…'),
                    prefixIcon: const CoinVloIcon(
                      CoinVloIconKind.search,
                      size: 20,
                      inheritColor: true,
                    ),
                    suffixIcon: _q.isEmpty
                        ? null
                        : IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () {
                              _search.clear();
                              setState(() => _q = '');
                            },
                          ),
                    filled: true,
                    isDense: true,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                  onChanged: (v) => setState(() => _q = v),
                ),
              ),
            Flexible(
              child: shown.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        tr('Tidak ditemukan', 'No results'),
                        style: tt.bodyMedium?.copyWith(color: cs.outline),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      itemCount: shown.length,
                      itemBuilder: (_, i) {
                        final it = shown[i];
                        final isSel = it.value == widget.current;
                        return ListTile(
                          enabled: it.enabled,
                          selected: isSel,
                          title: DefaultTextStyle.merge(
                            style: tt.bodyLarge ?? const TextStyle(),
                            child: it.child,
                          ),
                          trailing: isSel
                              ? Icon(Icons.check, color: cs.primary)
                              : null,
                          onTap: () =>
                              Navigator.pop(context, _Picked<T>(it.value)),
                        );
                      },
                    ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// Plain text of a menu item's child, so the search box can match it. Walks
/// the common layout widgets; anything else contributes nothing.
String widgetText(Widget w) {
  if (w is Text) return w.data ?? w.textSpan?.toPlainText() ?? '';
  if (w is Row) return w.children.map(widgetText).join(' ');
  if (w is Column) return w.children.map(widgetText).join(' ');
  if (w is Flexible) return widgetText(w.child);
  if (w is Padding && w.child != null) return widgetText(w.child!);
  if (w is SizedBox && w.child != null) return widgetText(w.child!);
  if (w is Align && w.child != null) return widgetText(w.child!);
  if (w is Center && w.child != null) return widgetText(w.child!);
  if (w is Container && w.child != null) return widgetText(w.child!);
  return '';
}

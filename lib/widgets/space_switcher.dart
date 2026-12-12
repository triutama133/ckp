import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';

/// "Dicatat ke: Pribadi / Keluarga" as one tap. It reads and writes
/// [ActiveSpace], so every tab shows the same choice. Hidden when the user has
/// no group, because there is nothing to choose.
class SpaceSwitcher extends StatefulWidget {
  /// Defaults to "Dicatat ke" / "Record to" in the app language.
  final String? label;

  /// Show a lone "Pribadi" chip when there is no group, for screens that
  /// always need the row on screen (a guided tour points at it).
  final bool showWhenAlone;

  const SpaceSwitcher({super.key, this.label, this.showWhenAlone = false});

  @override
  State<SpaceSwitcher> createState() => _SpaceSwitcherState();
}

class _SpaceSwitcherState extends State<SpaceSwitcher> {
  List<Group> _groups = const [];
  StreamSubscription<RealtimeChangeEvent>? _sub;

  @override
  void initState() {
    super.initState();
    ActiveSpace.instance.groupId.addListener(_onSpaceChanged);
    _sub = RealtimeSyncService.instance.onChange.listen((event) {
      if (event.table == 'groups' || event.table == 'group_members') _load();
    });
    _load();
  }

  @override
  void dispose() {
    ActiveSpace.instance.groupId.removeListener(_onSpaceChanged);
    _sub?.cancel();
    super.dispose();
  }

  void _onSpaceChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    final groups = await DBService.instance.getGroups();
    if (!mounted) return;
    setState(() => _groups = groups);
    final current = ActiveSpace.instance.groupId.value;
    if (current != null && !groups.any((g) => g.id == current)) {
      await ActiveSpace.instance.select(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_groups.isEmpty && !widget.showWhenAlone) {
      return const SizedBox.shrink();
    }
    final cs = Theme.of(context).colorScheme;
    final current = ActiveSpace.instance.groupId.value;
    return Row(
      children: [
        Text(
          (widget.label ?? tr('Dicatat ke', 'Record to')),
          style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  avatar: const CoinVloIcon(
                    CoinVloIconKind.person,
                    size: 16,
                    inheritColor: true,
                  ),
                  label: Text(tr('Pribadi', 'Personal')),
                  showCheckmark: false,
                  selected: current == null,
                  onSelected: (_) => ActiveSpace.instance.select(null),
                ),
                for (final g in _groups) ...[
                  const SizedBox(width: 8),
                  ChoiceChip(
                    avatar: const CoinVloIcon(
                      CoinVloIconKind.group,
                      size: 16,
                      inheritColor: true,
                    ),
                    label: Text(g.name),
                    showCheckmark: false,
                    selected: current == g.id,
                    onSelected: (_) => ActiveSpace.instance.select(g.id),
                  ),
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}

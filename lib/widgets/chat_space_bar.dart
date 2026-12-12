import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';
import 'package:catatan_keuangan_pintar/screens/accept_invite.dart';
import 'package:catatan_keuangan_pintar/screens/group_settings.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';

/// The "Personal | your Groups | + Group" strip at the top of Chat: switch
/// space, rename / manage / delete a Group (long-press), create or join one.
/// It talks to the local database itself and tells the screen what changed.
class ChatSpaceBar extends StatelessWidget {
  final List<Group> groups;
  final String? selectedGroupId;
  final ValueChanged<List<Group>> onGroupsChanged;

  /// Switch the chat to this space (null = Personal). [catchUp] also fetches
  /// messages missed while away, for a Group the user just tapped.
  final Future<void> Function(String? groupId, {bool catchUp}) onSelect;

  const ChatSpaceBar({
    super.key,
    required this.groups,
    required this.selectedGroupId,
    required this.onGroupsChanged,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    const uuid = Uuid();
    return Container(
      height: 56,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          const SizedBox(width: 12),
          ChoiceChip(
            avatar: const CoinVloIcon(CoinVloIconKind.person, size: 16),
            label: Text(tr('Pribadi', 'Personal')),
            showCheckmark: false,
            selected: selectedGroupId == null,
            onSelected: (_) async {
              await onSelect(null);
            },
          ),
          const SizedBox(width: 8),
          ...groups.map(
            (g) => Padding(
              padding: const EdgeInsets.only(right: 8.0),
              child: GestureDetector(
                onLongPress: () async {
                  final choice = await showModalBottomSheet<String?>(
                    context: context,
                    builder: (ctx) => SafeArea(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ListTile(
                            leading: const CoinVloIcon(
                              CoinVloIconKind.manualEdit,
                              size: 22,
                            ),
                            title: Text(tr('Ubah nama grup', 'Rename group')),
                            onTap: () => Navigator.of(ctx).pop('edit'),
                          ),
                          ListTile(
                            leading: const CoinVloIcon(
                              CoinVloIconKind.group,
                              size: 22,
                            ),
                            title: Text(tr('Kelola anggota', 'Manage members')),
                            onTap: () => Navigator.of(ctx).pop('settings'),
                          ),
                          ListTile(
                            leading: CoinVloIcon(
                              CoinVloIconKind.trash,
                              size: 22,
                              color: Theme.of(context).colorScheme.error,
                            ),
                            title: Text(tr('Hapus grup', 'Delete group')),
                            onTap: () => Navigator.of(ctx).pop('delete'),
                          ),
                          ListTile(
                            leading: const Icon(Icons.close),
                            title: Text(tr('Tutup', 'Close')),
                            onTap: () => Navigator.of(ctx).pop(null),
                          ),
                        ],
                      ),
                    ),
                  );

                  if (!context.mounted) return;

                  if (choice == 'edit') {
                    final editNameCtrl = TextEditingController(text: g.name);
                    ModalRoute<dynamic>? editRoute;
                    try {
                      await showDialog(
                        context: context,
                        builder: (ctx) {
                          editRoute ??= ModalRoute.of(ctx);
                          return AlertDialog(
                            title: Text(tr('Ubah Nama Grup', 'Rename Group')),
                            content: TextField(
                              controller: editNameCtrl,
                              decoration: InputDecoration(
                                labelText: tr('Nama baru', 'New name'),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.of(ctx).pop(),
                                child: Text(tr('Batal', 'Cancel')),
                              ),
                              ElevatedButton(
                                onPressed: () async {
                                  final newName = editNameCtrl.text.trim();
                                  if (newName.isNotEmpty) {
                                    final updated = Group(
                                      id: g.id,
                                      name: newName,
                                      description: g.description,
                                      icon: g.icon,
                                      createdAt: g.createdAt,
                                      createdBy: g.createdBy,
                                    );
                                    await DBService.instance.updateGroup(
                                      updated,
                                    );
                                    final gs2 = await DBService.instance
                                        .getGroups();
                                    onGroupsChanged(gs2);
                                  }
                                  if (ctx.mounted) Navigator.of(ctx).pop();
                                },
                                child: Text(tr('Simpan', 'Save')),
                              ),
                            ],
                          );
                        },
                      );
                    } finally {
                      disposeAfterRoute(editRoute, [editNameCtrl]);
                    }
                  } else if (choice == 'settings') {
                    final deleted = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => GroupSettingsScreen(
                          groupId: g.id,
                          currentUserId: AuthService.instance.userId,
                        ),
                      ),
                    );
                    if (deleted == true) {
                      final gs2 = await DBService.instance.getGroups();
                      onGroupsChanged(gs2);
                      if (selectedGroupId == g.id) {
                        await onSelect(null);
                      }
                    }
                  } else if (choice == 'delete') {
                    final confirm = await showDialog<bool>(
                      context: context,
                      builder: (ctx) => AlertDialog(
                        title: Text(tr('Hapus Grup', 'Delete Group')),
                        content: Text(
                          tr(
                            'Yakin ingin menghapus grup ini?',
                            'Are you sure you want to delete this group?',
                          ),
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: Text(tr('Batal', 'Cancel')),
                          ),
                          ElevatedButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            child: Text(tr('Hapus', 'Delete')),
                          ),
                        ],
                      ),
                    );

                    if (confirm == true) {
                      await DBService.instance.deleteGroup(g.id);
                      final gs2 = await DBService.instance.getGroups();
                      onGroupsChanged(gs2);

                      if (selectedGroupId == g.id) {
                        await onSelect(null);
                      }
                    }
                  }
                },
                child: ChoiceChip(
                  label: Text(g.name),
                  selected: selectedGroupId == g.id,
                  onSelected: (_) async {
                    await onSelect(g.id, catchUp: true);
                  },
                ),
              ),
            ),
          ),
          ActionChip(
            avatar: const CoinVloIcon(CoinVloIconKind.group, size: 18),
            label: Text(tr('Grup', 'Group')),
            tooltip: tr(
              'Buat grup baru atau gabung dengan undangan',
              'Create a new group or join via invite',
            ),
            onPressed: () async {
              // Groups are the one thing that syncs, so they need an
              // account. A guest would create a group that can never
              // sync and has no owner.
              if (!AuthService.instance.isLoggedIn) {
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(
                    SnackBar(
                      content: Text(
                        tr(
                          'Masuk dulu untuk membuat atau bergabung ke grup. Catatan pribadimu tetap di HP ini.',
                          'Sign in to create or join a group. Your personal records stay on this phone.',
                        ),
                      ),
                      action: SnackBarAction(
                        label: tr('Masuk', 'Sign in'),
                        onPressed: () => context.go('/login'),
                      ),
                    ),
                  );
                return;
              }
              final choice = await showModalBottomSheet<String>(
                context: context,
                showDragHandle: true,
                builder: (sheetContext) => SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ListTile(
                        leading: const Icon(Icons.add_circle_outline),
                        title: Text(tr('Buat grup baru', 'Create group')),
                        subtitle: Text(
                          tr(
                            'Catat bareng keluarga atau pasangan',
                            'Track finances together with family or partner',
                          ),
                        ),
                        onTap: () => Navigator.pop(sheetContext, 'create'),
                      ),
                      ListTile(
                        leading: const Icon(Icons.input),
                        title: Text(
                          tr('Gabung dengan undangan', 'Join with invite'),
                        ),
                        subtitle: Text(
                          tr(
                            'Punya kode dari anggota grup',
                            'Have a code from a group member',
                          ),
                        ),
                        onTap: () => Navigator.pop(sheetContext, 'join'),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ),
                ),
              );
              if (!context.mounted) return;
              if (choice == 'join') {
                await Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AcceptInviteScreen()),
                );
                final gs2 = await DBService.instance.getGroups();
                onGroupsChanged(gs2);
              } else if (choice == 'create') {
                final nameCtrl = TextEditingController();
                final descCtrl = TextEditingController();
                ModalRoute<dynamic>? createRoute;

                try {
                  await showDialog<bool?>(
                    context: context,
                    builder: (ctx) {
                      createRoute ??= ModalRoute.of(ctx);
                      return AlertDialog(
                        title: Text(tr('Buat Grup Baru', 'Create New Group')),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextField(
                              controller: nameCtrl,
                              decoration: InputDecoration(
                                labelText: tr('Nama grup', 'Group name'),
                              ),
                            ),
                            TextField(
                              controller: descCtrl,
                              decoration: InputDecoration(
                                labelText: tr(
                                  'Deskripsi (opsional)',
                                  'Description (optional)',
                                ),
                              ),
                            ),
                          ],
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            child: Text(tr('Batal', 'Cancel')),
                          ),
                          ElevatedButton(
                            onPressed: () async {
                              final name = nameCtrl.text.trim();
                              if (name.isEmpty) return;

                              final id = uuid.v4();
                              final g = Group(
                                id: id,
                                name: name,
                                description: descCtrl.text.trim().isEmpty
                                    ? null
                                    : descCtrl.text.trim(),
                                icon: null,
                                createdAt: DateTime.now(),
                                createdBy: AuthService.instance.userId,
                              );

                              await DBService.instance.insertGroup(g);
                              RealtimeSyncService.instance.notifyLocalChange(
                                table: 'groups',
                                id: g.id,
                              );
                              final member = GroupMember(
                                id: 'gm_${id}_${AuthService.instance.userId}',
                                groupId: id,
                                userId: AuthService.instance.userId,
                                role: 'owner',
                                status: 'accepted',
                                joinedAt: DateTime.now(),
                              );
                              await DBService.instance.insertGroupMember(
                                member,
                              );
                              RealtimeSyncService.instance.notifyLocalChange(
                                table: 'group_members',
                                id: member.id,
                              );
                              final gs2 = await DBService.instance.getGroups();
                              onGroupsChanged(gs2);
                              await onSelect(id);
                              unawaited(_pushNewGroup());

                              if (ctx.mounted) {
                                Navigator.of(ctx).pop(true);
                              }
                            },
                            child: Text(tr('Buat', 'Create')),
                          ),
                        ],
                      );
                    },
                  );
                } finally {
                  disposeAfterRoute(createRoute, [nameCtrl, descCtrl]);
                }
              }
            },
          ),
          const SizedBox(width: 12),
        ],
      ),
    );
  }

  /// A new Group reaches the cloud now, not on the next app resume: until it
  /// is there, invites cannot be redeemed and its chat messages stay queued.
  Future<void> _pushNewGroup() async {
    try {
      await SyncService.instance.syncAll();
      await AutoSyncService.instance.syncNow();
    } catch (_) {
      // Offline or signed out: the next sync picks it up.
    }
  }
}

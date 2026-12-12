import 'dart:async';

import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/auth_errors.dart';
import 'package:catatan_keuangan_pintar/services/invite_link.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';
import 'package:catatan_keuangan_pintar/widgets/group_encryption_card.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';

class GroupSettingsScreen extends StatefulWidget {
  final String groupId;
  final String currentUserId;

  GroupSettingsScreen({Key? key, required this.groupId, String? currentUserId})
    : currentUserId = currentUserId ?? AuthService.instance.userId,
      super(key: key);

  @override
  _GroupSettingsScreenState createState() => _GroupSettingsScreenState();
}

class _GroupSettingsScreenState extends State<GroupSettingsScreen> {
  List<GroupMember> _members = [];
  bool _loading = true;
  String _groupName = 'Grup';

  StreamSubscription<RealtimeChangeEvent>? _realtimeSub;

  @override
  void initState() {
    super.initState();
    _loadGroup();
    _loadMembers();
    // Someone joined, left or changed role while this screen is open.
    _realtimeSub = RealtimeSyncService.instance.onChange.listen((event) {
      if (event.table == 'group_members') _loadMembers();
    });
    unawaited(_refreshFromCloud());
  }

  /// Realtime does not always deliver a join, so open with what the cloud
  /// knows now: a member who joined while this phone was not looking appears.
  Future<void> _refreshFromCloud() async {
    if (!AuthService.instance.isLoggedIn) return;
    try {
      await SyncService.instance.syncAll();
      if (!mounted) return;
      await _loadGroup();
      await _loadMembers();
    } catch (_) {
      // Offline: the list shows what this phone already has.
    }
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    super.dispose();
  }

  Future<void> _loadGroup() async {
    final groups = await DBService.instance.getGroups();
    if (!mounted) return;
    final group = groups.where((g) => g.id == widget.groupId).toList();
    if (group.isNotEmpty) {
      setState(() {
        _groupName = group.first.name;
      });
    }
  }

  Future<void> _loadMembers() async {
    if (mounted) setState(() => _loading = true);
    final members = await GroupService.instance.getMembers(widget.groupId);
    if (!mounted) return;
    setState(() {
      _members = members;
      _loading = false;
    });
  }

  /// A person's name for a user id, for lists that only carry the id.
  String _memberName(String userId) {
    final m = _members.where((m) => m.userId == userId).firstOrNull;
    return m == null ? tr('anggota', 'member') : _displayName(m);
  }

  GroupMember? get _currentMember =>
      _members.where((m) => m.userId == widget.currentUserId).firstOrNull;

  bool get _isOwner => _currentMember?.role == 'owner';
  bool get _isOwnerOrAdmin =>
      _currentMember?.role == 'owner' || _currentMember?.role == 'admin';

  String _displayName(GroupMember m) {
    final fullName = m.fullName?.trim();
    if (fullName != null && fullName.isNotEmpty) return fullName;
    final email = m.email?.trim();
    if (email != null && email.isNotEmpty) return email;
    return m.userId;
  }

  String? _displaySubtitle(GroupMember m) {
    final fullName = m.fullName?.trim();
    final email = m.email?.trim();
    if (fullName != null && fullName.isNotEmpty) {
      if (email != null && email.isNotEmpty) return email;
      return m.userId;
    }
    if (email != null && email.isNotEmpty) return m.userId;
    return null;
  }

  String _displayInitial(GroupMember m) {
    final name = _displayName(m);
    return name.isNotEmpty ? name.substring(0, 1).toUpperCase() : '?';
  }

  Future<void> _promote(GroupMember m, String role) async {
    await GroupService.instance.promoteMember(m.id, role);
    await _loadMembers();
  }

  Future<void> _remove(GroupMember m) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Hapus member', 'Remove member')),
        content: Text(
          tr(
            'Hapus ${_displayName(m)} dari grup?',
            'Remove ${_displayName(m)} from this group?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Batal', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Hapus', 'Remove')),
          ),
        ],
      ),
    );
    if (ok == true) {
      await GroupService.instance.removeMember(m.id);
      // The removed person still holds the old key; make a new one for the rest.
      try {
        await E2ee.service?.rotateIfMembersLeft(widget.groupId);
      } catch (_) {
        // The next sync by the owner retries this.
      }
      await _loadMembers();
    }
  }

  Future<void> _createInvite() async {
    try {
      final invite = await GroupService.instance.generateInvite(
        widget.groupId,
        widget.currentUserId,
      );
      await Clipboard.setData(ClipboardData(text: invite.token));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Undangan dibuat. Pilih cara mengirim.',
              'Invite created. Choose how to share.',
            ),
          ),
        ),
      );
      await _shareInvite(invite.token);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Undangan belum bisa dibuat. Cek internet lalu coba lagi.\n$e',
              'Could not create invite. Check your connection and try again.\n$e',
            ),
          ),
        ),
      );
    }
  }

  /// Opens the phone's share sheet with the invite link and code.
  Future<void> _shareInvite(String token) async {
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: inviteMessage(token, groupName: _groupName),
          subject: tr('Undangan grup', 'Group invite'),
        ),
      );
    } catch (_) {
      await Clipboard.setData(
        ClipboardData(text: inviteMessage(token, groupName: _groupName)),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Pesan undangan disalin ke clipboard',
              'Invite message copied to clipboard',
            ),
          ),
        ),
      );
    }
  }

  Future<void> _inviteByEmail() async {
    final emailCtrl = TextEditingController();
    ModalRoute<dynamic>? route;
    try {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) {
          route ??= ModalRoute.of(ctx);
          return AlertDialog(
            title: Text(
              tr('Undang Pengguna dengan Email', 'Invite User by Email'),
            ),
            content: TextField(
              controller: emailCtrl,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(
                labelText: tr('Email pengguna', 'User email'),
                hintText: 'name@email.com',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('Batal', 'Cancel')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('Kirim', 'Send')),
              ),
            ],
          );
        },
      );

      if (ok == true) {
        final email = emailCtrl.text.trim();
        if (!isValidEmail(email)) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr('Format email tidak valid', 'Invalid email address'),
                ),
              ),
            );
          }
          return;
        }
        try {
          await GroupService.instance.inviteByEmail(
            widget.groupId,
            widget.currentUserId,
            email,
            groupName: _groupName,
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr('Undangan berhasil dikirim', 'Invitation sent'),
                ),
              ),
            );
          }
        } catch (e) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr('Gagal mengundang: $e', 'Failed to send invite: $e'),
                ),
              ),
            );
          }
        }
      }
    } finally {
      disposeAfterRoute(route, [emailCtrl]);
    }
  }

  Future<void> _showQrCode(String token) async {
    final deep = inviteLinkFor(token);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('QR Code Undangan', 'Invite QR Code')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // A fixed box: the dialog asks its children for their natural
            // width, which the QR widget (it uses a LayoutBuilder) cannot give.
            SizedBox(
              width: 200,
              height: 200,
              child: QrImageView(
                data: deep,
                version: QrVersions.auto,
                size: 200.0,
                backgroundColor: Theme.of(
                  context,
                ).colorScheme.surfaceContainerLow,
              ),
            ),
            const SizedBox(height: 16),
            Text('Token: $token', style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            Text(
              tr(
                'Scan QR code ini untuk bergabung',
                'Scan this QR code to join',
              ),
              style: TextStyle(
                fontSize: 10,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: deep));
              if (!mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    tr(
                      'Link disalin ke clipboard',
                      'Invite link copied to clipboard',
                    ),
                  ),
                ),
              );
            },
            child: Text(tr('Salin Link', 'Copy Link')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Tutup', 'Close')),
          ),
        ],
      ),
    );
  }

  Future<void> _showInvites() async {
    final invites = await DBService.instance.getInvitesForGroup(widget.groupId);
    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(tr('Undangan untuk grup', 'Group invitations')),
            ),
            if (invites.isEmpty)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  tr('Belum ada undangan aktif', 'No active invites'),
                ),
              ),
            ...invites.map(
              (i) => ListTile(
                title: Text(i.token),
                subtitle: Text(
                  '${tr('Dibuat oleh', 'Created by')}: ${_memberName(i.createdBy)}'
                  ' • ${tr('Berlaku sampai', 'Expires')} '
                  '${i.expiresAt == null ? '-' : formatLocalizedDate(i.expiresAt!.toLocal(), 'd MMM y, HH:mm')}',
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.qr_code),
                      onPressed: () async {
                        await _showQrCode(i.token);
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy),
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: i.token));
                        if (!mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              tr('Token disalin', 'Invite code copied'),
                            ),
                          ),
                        );
                      },
                    ),
                    IconButton(
                      icon: const CoinVloIcon(
                        CoinVloIconKind.share,
                        inheritColor: true,
                      ),
                      onPressed: () async {
                        await _shareInvite(i.token);
                      },
                    ),
                    IconButton(
                      icon: const CoinVloIcon(
                        CoinVloIconKind.trash,
                        inheritColor: true,
                      ),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (d) => AlertDialog(
                            title: Text(
                              tr('Batalkan Undangan', 'Revoke Invite'),
                            ),
                            content: Text(
                              tr(
                                'Batalkan undangan ini?',
                                'Revoke this invite?',
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(d, false),
                                child: Text(tr('Batal', 'Cancel')),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(d, true),
                                child: Text(tr('Batalkan', 'Revoke')),
                              ),
                            ],
                          ),
                        );
                        if (ok == true) {
                          await GroupService.instance.revokeInvite(i.id);
                          if (!mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text(
                                tr('Undangan dicabut', 'Invite revoked'),
                              ),
                            ),
                          );
                          await _loadMembers();
                          if (ctx.mounted) Navigator.of(ctx).pop();
                          if (mounted) await _showInvites();
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }

  Future<void> _deleteGroup() async {
    if (!_isOwner) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Hanya owner yang bisa menghapus grup',
                'Only the group owner can delete the group',
              ),
            ),
          ),
        );
      }
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Hapus Grup', 'Delete Group')),
        content: Text(
          tr(
            'Semua data grup akan dihapus. Lanjutkan?',
            'All group data will be deleted. Continue?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Batal', 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Hapus', 'Delete')),
          ),
        ],
      ),
    );

    if (ok == true) {
      await DBService.instance.deleteGroup(widget.groupId);
      if (ActiveSpace.instance.groupId.value == widget.groupId) {
        await ActiveSpace.instance.select(null);
      }
      RealtimeSyncService.instance.notifyLocalChange(
        table: 'groups',
        id: widget.groupId,
      );
      RealtimeSyncService.instance.notifyLocalChange(
        table: 'group_members',
        id: widget.groupId,
      );
      unawaited(SyncService.instance.pushNow());
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final f = context.finance;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(tr('Pengaturan Grup', 'Group Settings')),
        elevation: 0,
        actions: [
          HintIcon(
            title: tr('Panduan Pengaturan Grup', 'Group Settings Guide'),
            message: tr(
              'Di sini Anda bisa:\n\n'
                  '• Melihat daftar anggota grup dan perannya\n'
                  '• Mengundang anggota baru via email atau token\n'
                  '• Promosikan anggota menjadi admin\n'
                  '• Transfer ownership ke anggota lain\n'
                  '• Keluar dari grup atau hapus grup\n\n'
                  'Catatan: Hanya owner yang bisa menghapus grup.',
              'Here you can:\n\n'
                  '• View group members and their roles\n'
                  '• Invite new members by email or code\n'
                  '• Promote members to admin\n'
                  '• Transfer ownership to another member\n'
                  '• Leave or delete the group\n\n'
                  'Note: Only the owner can delete a group.',
            ),
            icon: Icons.help_outline,
          ),
          if (_isOwnerOrAdmin || _isOwner)
            PopupMenuButton<String>(
              icon: const Icon(Icons.more_vert),
              onSelected: (value) {
                if (value == 'invite') _createInvite();
                if (value == 'invite_email') _inviteByEmail();
                if (value == 'list') _showInvites();
                if (value == 'delete') _deleteGroup();
              },
              itemBuilder: (context) => [
                if (_isOwnerOrAdmin)
                  PopupMenuItem(
                    value: 'invite',
                    child: Row(
                      children: [
                        const Icon(Icons.person_add, size: 20),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            tr('Buat Invite', 'Create Invite'),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_isOwnerOrAdmin)
                  PopupMenuItem(
                    value: 'invite_email',
                    child: Row(
                      children: [
                        const Icon(Icons.email, size: 20),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            tr('Undang via Email', 'Invite via Email'),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_isOwnerOrAdmin)
                  PopupMenuItem(
                    value: 'list',
                    child: Row(
                      children: [
                        const Icon(Icons.list, size: 20),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            tr('Daftar Invite', 'Invite List'),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (_isOwner)
                  PopupMenuItem(
                    value: 'delete',
                    child: Row(
                      children: [
                        CoinVloIcon(
                          CoinVloIconKind.trash,
                          size: 20,
                          color: cs.error,
                        ),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Text(
                            tr('Hapus Grup', 'Delete Group'),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
        ],
      ),
      body: Column(
        children: [
          // Header Card
          Container(
            width: double.infinity,
            margin: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: cs.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                IconBadge(Icons.groups_outlined, color: cs.primary, size: 48),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr('Anggota grup', 'Group members'),
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        tr(
                          '${_members.length} anggota',
                          '${_members.length} ${_members.length == 1 ? 'member' : 'members'}',
                        ),
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_isOwnerOrAdmin)
                  FilledButton.tonalIcon(
                    onPressed: _createInvite,
                    icon: const Icon(Icons.person_add_alt_1, size: 18),
                    label: Text(tr('Undang', 'Invite')),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                    ),
                  ),
              ],
            ),
          ),

          GroupEncryptionCard(
            groupId: widget.groupId,
            isOwner: _isOwner,
            memberIds: _members.map((m) => m.userId).toSet(),
            nameOf: (id) {
              final m = _members.where((x) => x.userId == id).firstOrNull;
              return m == null ? tr('Anggota', 'A member') : _displayName(m);
            },
          ),

          // Members List
          Expanded(
            child: _loading
                ? ListView(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    physics: const NeverScrollableScrollPhysics(),
                    children: const [
                      Skeleton(height: 72),
                      SizedBox(height: 8),
                      Skeleton(height: 72),
                      SizedBox(height: 8),
                      Skeleton(height: 72),
                    ],
                  )
                : RefreshIndicator(
                    onRefresh: _loadMembers,
                    child: _members.isEmpty
                        ? ListView(
                            children: [
                              const SizedBox(height: 40),
                              EmptyState(
                                icon: Icons.people_outline,
                                title: tr(
                                  'Belum ada anggota',
                                  'No members yet',
                                ),
                                message: tr(
                                  'Undang anggota untuk bergabung.',
                                  'Invite members to join.',
                                ),
                              ),
                            ],
                          )
                        : ListView.separated(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                            itemCount: _members.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (ctx, i) {
                              final m = _members[i];
                              final canManage =
                                  _isOwnerOrAdmin &&
                                  m.userId != widget.currentUserId &&
                                  m.role != 'owner';
                              return _MemberCard(
                                name: _displayName(m),
                                initial: _displayInitial(m),
                                subtitle: _displaySubtitle(m),
                                role: m.role,
                                status: m.status,
                                canManage: canManage,
                                onPromote: () => _promote(m, 'admin'),
                                onDemote: () => _promote(m, 'member'),
                                onRemove: () => _remove(m),
                              );
                            },
                          ),
                  ),
          ),

          // Actions Section
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: cs.surfaceContainer),
            child: SafeArea(
              child: Column(
                children: [
                  if (_isOwner) ...[
                    SizedBox(
                      width: double.infinity,
                      height: 50,
                      child: OutlinedButton.icon(
                        onPressed: () async {
                          final members = await GroupService.instance
                              .getMembers(widget.groupId);
                          if (!context.mounted) return;
                          final choices = members
                              .where((mm) => mm.userId != widget.currentUserId)
                              .toList();

                          if (choices.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text(
                                  tr(
                                    'Tidak ada anggota lain untuk ditransfer ownership',
                                    'No other members available for ownership transfer',
                                  ),
                                ),
                                behavior: SnackBarBehavior.floating,
                              ),
                            );
                            return;
                          }

                          final pick = await showDialog<GroupMember?>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: Text(
                                tr('Transfer Ownership', 'Transfer Ownership'),
                              ),
                              content: SingleChildScrollView(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      tr(
                                        'Pilih anggota sebagai owner baru:',
                                        'Select a member to become the new owner:',
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    ...choices.map(
                                      (c) => ListTile(
                                        leading: CircleAvatar(
                                          child: Text(_displayInitial(c)),
                                        ),
                                        title: Text(_displayName(c)),
                                        subtitle: Text(
                                          _displaySubtitle(c) ?? c.role,
                                        ),
                                        onTap: () => Navigator.of(ctx).pop(c),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx),
                                  child: Text(tr('Batal', 'Cancel')),
                                ),
                              ],
                            ),
                          );

                          if (pick != null && context.mounted) {
                            final confirm = await showDialog<bool>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: Text(tr('Konfirmasi', 'Confirm')),
                                content: Text(
                                  tr(
                                    'Transfer ownership ke ${_displayName(pick)}? Anda akan menjadi admin.',
                                    'Transfer ownership to ${_displayName(pick)}? You will become an admin.',
                                  ),
                                ),
                                actions: [
                                  TextButton(
                                    onPressed: () => Navigator.pop(ctx, false),
                                    child: Text(tr('Batal', 'Cancel')),
                                  ),
                                  FilledButton(
                                    onPressed: () => Navigator.pop(ctx, true),
                                    child: Text(tr('Transfer', 'Transfer')),
                                  ),
                                ],
                              ),
                            );

                            if (confirm == true) {
                              await DBService.instance.transferOwnership(
                                widget.groupId,
                                pick.id,
                              );
                              if (context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Row(
                                      children: [
                                        const Icon(
                                          Icons.check_circle,
                                          color: Colors.white,
                                        ),
                                        const SizedBox(width: 12),
                                        Text(
                                          tr(
                                            'Ownership berhasil dipindahkan',
                                            'Ownership transferred',
                                          ),
                                        ),
                                      ],
                                    ),
                                    backgroundColor: f.income,
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                              await _loadMembers();
                            }
                          }
                        },
                        icon: const Icon(Icons.swap_horiz),
                        label: Text(
                          tr('Transfer Ownership', 'Transfer Ownership'),
                        ),
                        style: OutlinedButton.styleFrom(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: Text(tr('Keluar dari Grup', 'Leave Group')),
                            content: Text(
                              tr(
                                'Anda yakin ingin keluar dari grup ini?',
                                'Are you sure you want to leave this group?',
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: Text(tr('Batal', 'Cancel')),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                style: FilledButton.styleFrom(
                                  backgroundColor: Theme.of(
                                    ctx,
                                  ).colorScheme.error,
                                  foregroundColor: Theme.of(
                                    ctx,
                                  ).colorScheme.onError,
                                ),
                                child: Text(tr('Keluar', 'Leave')),
                              ),
                            ],
                          ),
                        );

                        if (confirm == true && context.mounted) {
                          try {
                            await DBService.instance.leaveGroup(
                              widget.groupId,
                              widget.currentUserId,
                            );
                            if (ActiveSpace.instance.groupId.value ==
                                widget.groupId) {
                              await ActiveSpace.instance.select(null);
                            }
                            RealtimeSyncService.instance.notifyLocalChange(
                              table: 'group_members',
                              id: widget.groupId,
                            );
                            RealtimeSyncService.instance.notifyLocalChange(
                              table: 'groups',
                              id: widget.groupId,
                            );
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    tr(
                                      'Anda telah keluar dari grup',
                                      'You have left the group',
                                    ),
                                  ),
                                  backgroundColor: f.income,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                              Navigator.of(context).pop(true);
                            }
                          } catch (e) {
                            if (context.mounted) {
                              if (e.toString().contains('owner_cannot_leave')) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      tr(
                                        'Anda adalah owner. Transfer ownership terlebih dahulu.',
                                        'You are the owner. Transfer ownership first.',
                                      ),
                                    ),
                                    backgroundColor: f.gold,
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      tr(
                                        'Gagal keluar: $e',
                                        'Failed to leave: $e',
                                      ),
                                    ),
                                    backgroundColor: cs.error,
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                            }
                          }
                        }
                      },
                      icon: const Icon(Icons.exit_to_app),
                      label: Text(tr('Keluar dari Grup', 'Leave Group')),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: cs.error,
                        side: BorderSide(color: cs.error),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MemberCard extends StatelessWidget {
  final String name;
  final String initial;
  final String? subtitle;
  final String role;
  final String status;
  final bool canManage;
  final VoidCallback onPromote;
  final VoidCallback onDemote;
  final VoidCallback onRemove;

  const _MemberCard({
    required this.name,
    required this.initial,
    required this.subtitle,
    required this.role,
    required this.status,
    required this.canManage,
    required this.onPromote,
    required this.onDemote,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;
    final isOwner = role == 'owner';
    final isAdmin = role == 'admin';
    final accent = isOwner
        ? f.gold
        : isAdmin
        ? f.saving
        : cs.onSurfaceVariant;

    // Membership statuses are invited | accepted | left.
    final String statusLabel;
    final Color statusColor;
    switch (status) {
      case 'accepted':
        statusLabel = tr('Aktif', 'Active');
        statusColor = f.income;
      case 'invited':
        statusLabel = tr('Menunggu konfirmasi', 'Pending invite');
        statusColor = f.gold;
      default:
        statusLabel = tr('Keluar', 'Left');
        statusColor = cs.onSurfaceVariant;
    }

    return AppCard(
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: accent.withValues(alpha: 0.16),
            child: Text(
              initial,
              style: tt.titleMedium?.copyWith(
                color: accent,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tt.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    if (isOwner || isAdmin) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          isOwner ? 'Owner' : 'Admin',
                          style: tt.labelSmall?.copyWith(
                            color: accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                  ),
                Text(
                  statusLabel,
                  style: tt.bodySmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (!isOwner && canManage)
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert, color: cs.onSurfaceVariant),
              onSelected: (v) {
                if (v == 'promote') onPromote();
                if (v == 'demote') onDemote();
                if (v == 'remove') onRemove();
              },
              itemBuilder: (c) => [
                if (!isAdmin)
                  PopupMenuItem(
                    value: 'promote',
                    child: Text(tr('Jadikan admin', 'Make admin')),
                  ),
                if (isAdmin)
                  PopupMenuItem(
                    value: 'demote',
                    child: Text(tr('Turunkan ke anggota', 'Demote to member')),
                  ),
                PopupMenuItem(
                  value: 'remove',
                  child: Text(
                    tr('Keluarkan dari grup', 'Remove from group'),
                    style: TextStyle(color: cs.error),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

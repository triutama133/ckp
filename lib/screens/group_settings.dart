import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/invite_link.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';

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

  @override
  void initState() {
    super.initState();
    _loadGroup();
    _loadMembers();
  }

  Future<void> _loadGroup() async {
    final groups = await DBService.instance.getGroups();
    final group = groups.where((g) => g.id == widget.groupId).toList();
    if (group.isNotEmpty) {
      setState(() {
        _groupName = group.first.name;
      });
    }
  }

  Future<void> _loadMembers() async {
    setState(() => _loading = true);
    final members = await GroupService.instance.getMembers(widget.groupId);
    setState(() {
      _members = members;
      _loading = false;
    });
  }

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
        title: Text('Hapus member'),
        content: Text('Hapus ${_displayName(m)} dari grup?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok == true) {
      await GroupService.instance.removeMember(m.id);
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
        const SnackBar(content: Text('Undangan dibuat. Pilih cara mengirim.')),
      );
      await _shareInvite(invite.token);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Undangan belum bisa dibuat. Cek internet lalu coba lagi.\n$e',
          ),
        ),
      );
    }
  }

  /// Opens the phone's share sheet with the invite link and code.
  Future<void> _shareInvite(String token) async {
    try {
      await SharePlus.instance.share(
        ShareParams(text: inviteMessage(token), subject: 'Undangan grup'),
      );
    } catch (_) {
      await Clipboard.setData(ClipboardData(text: inviteMessage(token)));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Pesan undangan disalin ke clipboard')),
      );
    }
  }

  Future<void> _inviteByEmail() async {
    final emailCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Undang Pengguna dengan Email'),
        content: TextField(
          controller: emailCtrl,
          keyboardType: TextInputType.emailAddress,
          decoration: const InputDecoration(
            labelText: 'Email pengguna',
            hintText: 'nama@email.com',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Kirim'),
          ),
        ],
      ),
    );

    if (ok == true) {
      final email = emailCtrl.text.trim();
      try {
        await GroupService.instance.inviteByEmail(
          widget.groupId,
          widget.currentUserId,
          email,
          groupName: _groupName,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Undangan berhasil dikirim')),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text('Gagal mengundang: $e')));
        }
      }
    }
  }

  Future<void> _showQrCode(String token) async {
    final deep = inviteLinkFor(token);
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('QR Code Invite'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(
              data: deep,
              version: QrVersions.auto,
              size: 200.0,
              backgroundColor: Theme.of(
                context,
              ).colorScheme.surfaceContainerLow,
            ),
            const SizedBox(height: 16),
            Text('Token: $token', style: const TextStyle(fontSize: 12)),
            const SizedBox(height: 8),
            Text(
              'Scan QR code ini untuk bergabung',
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
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Link disalin ke clipboard')),
              );
            },
            child: const Text('Copy Link'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  Future<void> _showInvites() async {
    final invites = await DBService.instance.getInvitesForGroup(widget.groupId);
    await showModalBottomSheet(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(title: Text('Invites untuk grup')),
            ...invites.map(
              (i) => ListTile(
                title: Text(i.token),
                subtitle: Text(
                  'Dibuat oleh: ${i.createdBy} • Exp: ${i.expiresAt ?? '-'}',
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
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Token disalin')),
                        );
                      },
                    ),
                    IconButton(
                      icon: const Icon(Icons.share),
                      onPressed: () async {
                        await _shareInvite(i.token);
                      },
                    ),
                    IconButton(
                      icon: Icon(Icons.delete_forever),
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (d) => AlertDialog(
                            title: const Text('Revoke Invite'),
                            content: const Text('Batalkan invite ini?'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(d, false),
                                child: const Text('Batal'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(d, true),
                                child: const Text('Revoke'),
                              ),
                            ],
                          ),
                        );
                        if (ok == true) {
                          await GroupService.instance.revokeInvite(i.id);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('Invite dicabut')),
                          );
                          await _loadMembers();
                          Navigator.of(ctx).pop();
                          await _showInvites();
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
    print('🔍 Delete group check:');
    print('   Current user ID: ${widget.currentUserId}');
    print('   Members loaded: ${_members.length}');
    for (final m in _members) {
      print(
        '   - Member: userId=${m.userId}, role=${m.role}, email=${m.email}',
      );
    }

    final isOwner = _members.any(
      (m) => m.userId == widget.currentUserId && m.role == 'owner',
    );
    print('   Is owner? $isOwner');

    if (!isOwner) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Hanya owner yang bisa menghapus grup')),
        );
      }
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus Grup'),
        content: const Text('Semua data grup akan dihapus. Lanjutkan?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );

    if (ok == true) {
      await DBService.instance.deleteGroup(widget.groupId);
      RealtimeSyncService.instance.notifyLocalChange(
        table: 'groups',
        id: widget.groupId,
      );
      RealtimeSyncService.instance.notifyLocalChange(
        table: 'group_members',
        id: widget.groupId,
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text('Pengaturan Grup'),
        elevation: 0,
        actions: [
          HintIcon(
            title: 'Panduan Pengaturan Grup',
            message:
                'Di sini Anda bisa:\n\n'
                '• Melihat daftar anggota grup dan perannya\n'
                '• Mengundang anggota baru via email atau token\n'
                '• Promosikan anggota menjadi admin\n'
                '• Transfer ownership ke anggota lain\n'
                '• Keluar dari grup atau hapus grup\n\n'
                'Catatan: Hanya owner yang bisa menghapus grup.',
            icon: Icons.help_outline,
          ),
          PopupMenuButton<String>(
            icon: const Icon(Icons.more_vert),
            onSelected: (value) {
              if (value == 'invite') _createInvite();
              if (value == 'invite_email') _inviteByEmail();
              if (value == 'list') _showInvites();
              if (value == 'delete') _deleteGroup();
            },
            itemBuilder: (context) => [
              const PopupMenuItem(
                value: 'invite',
                child: Row(
                  children: [
                    Icon(Icons.person_add, size: 20),
                    SizedBox(width: 12),
                    Text('Buat Invite'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'invite_email',
                child: Row(
                  children: [
                    Icon(Icons.email, size: 20),
                    SizedBox(width: 12),
                    Text('Undang via Email'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'list',
                child: Row(
                  children: [
                    Icon(Icons.list, size: 20),
                    SizedBox(width: 12),
                    Text('Daftar Invite'),
                  ],
                ),
              ),
              const PopupMenuItem(
                value: 'delete',
                child: Row(
                  children: [
                    Icon(Icons.delete_forever, size: 20, color: Colors.red),
                    SizedBox(width: 12),
                    Text('Hapus Grup'),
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
              color: Theme.of(context).colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Row(
              children: [
                IconBadge(
                  Icons.groups_outlined,
                  color: Theme.of(context).colorScheme.primary,
                  size: 48,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Anggota grup',
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '${_members.length} anggota',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: _createInvite,
                  icon: const Icon(Icons.person_add_alt_1, size: 18),
                  label: const Text('Undang'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                  ),
                ),
              ],
            ),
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
                            children: const [
                              SizedBox(height: 40),
                              EmptyState(
                                icon: Icons.people_outline,
                                title: 'Belum ada anggota',
                                message: 'Undang anggota untuk bergabung.',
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
                              return _MemberCard(
                                name: _displayName(m),
                                initial: _displayInitial(m),
                                subtitle: _displaySubtitle(m),
                                role: m.role,
                                status: m.status,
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
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainer,
            ),
            child: SafeArea(
              child: Column(
                children: [
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final members = await GroupService.instance.getMembers(
                          widget.groupId,
                        );
                        final choices = members
                            .where((mm) => mm.userId != widget.currentUserId)
                            .toList();

                        if (choices.isEmpty) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text(
                                'Tidak ada anggota lain untuk ditransfer ownership',
                              ),
                              behavior: SnackBarBehavior.floating,
                            ),
                          );
                          return;
                        }

                        final pick = await showDialog<GroupMember?>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Transfer Ownership'),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text('Pilih anggota sebagai owner baru:'),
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
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx),
                                child: const Text('Batal'),
                              ),
                            ],
                          ),
                        );

                        if (pick != null && context.mounted) {
                          final confirm = await showDialog<bool>(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              title: const Text('Konfirmasi'),
                              content: Text(
                                'Transfer ownership ke ${_displayName(pick)}? Anda akan menjadi admin.',
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: const Text('Batal'),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: const Text('Transfer'),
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
                                const SnackBar(
                                  content: Row(
                                    children: [
                                      Icon(
                                        Icons.check_circle,
                                        color: Colors.white,
                                      ),
                                      SizedBox(width: 12),
                                      Text('Ownership berhasil dipindahkan'),
                                    ],
                                  ),
                                  backgroundColor: Colors.green,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                            }
                            await _loadMembers();
                          }
                        }
                      },
                      icon: const Icon(Icons.swap_horiz),
                      label: const Text('Transfer Ownership'),
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Keluar dari Grup'),
                            content: const Text(
                              'Anda yakin ingin keluar dari grup ini?',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Batal'),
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
                                child: const Text('Keluar'),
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
                                const SnackBar(
                                  content: Text('Anda telah keluar dari grup'),
                                  backgroundColor: Colors.green,
                                  behavior: SnackBarBehavior.floating,
                                ),
                              );
                              Navigator.of(context).pop(true);
                            }
                          } catch (e) {
                            if (context.mounted) {
                              if (e.toString().contains('owner_cannot_leave')) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Anda adalah owner. Transfer ownership terlebih dahulu.',
                                    ),
                                    backgroundColor: Colors.orange,
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              } else {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Gagal keluar: $e'),
                                    backgroundColor: Colors.red,
                                    behavior: SnackBarBehavior.floating,
                                  ),
                                );
                              }
                            }
                          }
                        }
                      },
                      icon: const Icon(Icons.exit_to_app),
                      label: const Text('Keluar dari Grup'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.error,
                        ),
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
  final VoidCallback onPromote;
  final VoidCallback onDemote;
  final VoidCallback onRemove;

  const _MemberCard({
    required this.name,
    required this.initial,
    required this.subtitle,
    required this.role,
    required this.status,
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
        statusLabel = 'Aktif';
        statusColor = f.income;
      case 'invited':
        statusLabel = 'Menunggu konfirmasi';
        statusColor = f.gold;
      default:
        statusLabel = 'Keluar';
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
          if (!isOwner)
            PopupMenuButton<String>(
              icon: Icon(Icons.more_vert, color: cs.onSurfaceVariant),
              onSelected: (v) {
                if (v == 'promote') onPromote();
                if (v == 'demote') onDemote();
                if (v == 'remove') onRemove();
              },
              itemBuilder: (c) => [
                if (!isAdmin)
                  const PopupMenuItem(
                    value: 'promote',
                    child: Text('Jadikan admin'),
                  ),
                if (isAdmin)
                  const PopupMenuItem(
                    value: 'demote',
                    child: Text('Turunkan ke anggota'),
                  ),
                PopupMenuItem(
                  value: 'remove',
                  child: Text(
                    'Keluarkan dari grup',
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

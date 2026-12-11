import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/e2ee_service.dart';
import 'package:catatan_keuangan_pintar/services/e2ee/group_encryption.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

/// Shows whether a Group is end-to-end encrypted and lets its owner turn that
/// on. Wording is deliberately plain about what is and is not protected.
class GroupEncryptionCard extends StatefulWidget {
  final String groupId;
  final bool isOwner;

  /// Shows a member's name for a user id (for "X's key changed" notices).
  final String Function(String userId) nameOf;

  /// Only notices about people in this Group are shown.
  final Set<String> memberIds;

  const GroupEncryptionCard({
    super.key,
    required this.groupId,
    required this.isOwner,
    required this.nameOf,
    required this.memberIds,
  });

  @override
  State<GroupEncryptionCard> createState() => _GroupEncryptionCardState();
}

class _GroupEncryptionCardState extends State<GroupEncryptionCard> {
  GroupEncryptionState? _state;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    E2ee.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    E2ee.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final s = E2ee.service;
    if (s == null) return;
    try {
      await s.refreshGroup(widget.groupId);
      final st = await s.stateOf(widget.groupId);
      if (mounted) setState(() => _state = st);
    } catch (_) {
      // Offline: keep showing what we last knew.
    }
  }

  Future<void> _turnOn() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Aktifkan enkripsi?', 'Turn on encryption?')),
        content: Text(
          tr(
            'Isi grup ini (transaksi, catatan, chat) akan dikunci dengan kunci '
                'yang hanya dimiliki anggota. Server tidak bisa membacanya lagi.\n\n'
                'Yang tetap terlihat server: nama grup, daftar anggota, waktu, dan '
                'jumlah data. Data pribadi Anda memang tidak pernah dikirim.\n\n'
                'Jika seseorang ganti HP, anggota lain harus membuka aplikasi '
                'sekali agar kunci dibagikan ulang.',
            'The contents of this Group (transactions, notes, chat) will be '
                'locked with a key only members hold. The server can no longer '
                'read them.\n\n'
                'The server can still see: the Group name, the member list, '
                'timestamps and how much data there is. Your personal data is '
                'never uploaded anyway.\n\n'
                'If someone gets a new phone, another member has to open the '
                'app once so the key can be shared again.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(tr('Batal', 'Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(tr('Aktifkan', 'Turn on')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await GroupEncryption.enable(widget.groupId);
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Belum berhasil. Pastikan online lalu coba lagi.',
              'Could not do that. Check you are online and try again.',
            ),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refresh() async {
    setState(() => _busy = true);
    await E2ee.syncGroups([widget.groupId]);
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _showSafetyNumber() async {
    final s = E2ee.service;
    if (s == null) return;
    final mine = await s.myFingerprint;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Nomor keamanan saya', 'My safety number')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectableText(
              mine,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              tr(
                'Bandingkan dengan nomor di HP anggota lain, lewat telepon atau '
                    'bertemu langsung. Jika sama, tidak ada pihak ketiga di antara kalian.',
                'Compare this with the number on the other member\'s phone, by '
                    'phone or in person. If they match, nobody is in between.',
              ),
              style: Theme.of(ctx).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(tr('Tutup', 'Close')),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = E2ee.service;
    final st = _state;
    if (s == null || st == null) return const SizedBox.shrink();
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;

    late final IconData icon;
    late final String title;
    late final String body;
    final actions = <Widget>[];

    switch (st) {
      case GroupEncryptionState.off:
        icon = Icons.lock_open_outlined;
        title = tr('Belum dienkripsi', 'Not encrypted');
        body = widget.isOwner
            ? tr(
                'Isi grup ini masih bisa dibaca server. Aktifkan enkripsi agar hanya anggota yang bisa membacanya.',
                'The server can still read this Group. Turn on encryption so only members can.',
              )
            : tr(
                'Pemilik grup bisa mengaktifkan enkripsi untuk grup ini.',
                'The owner can turn on encryption for this Group.',
              );
        if (widget.isOwner) {
          actions.add(
            FilledButton.tonal(
              onPressed: _busy ? null : _turnOn,
              child: Text(tr('Aktifkan enkripsi', 'Turn on encryption')),
            ),
          );
        }
      case GroupEncryptionState.ready:
        icon = Icons.lock_outline;
        title = tr('Terenkripsi end-to-end', 'End-to-end encrypted');
        body = tr(
          'Hanya anggota grup yang bisa membaca isinya. Server hanya melihat nama grup, anggota, dan waktu.',
          'Only Group members can read the contents. The server only sees the Group name, members and timestamps.',
        );
        actions.add(
          TextButton(
            onPressed: _showSafetyNumber,
            child: Text(tr('Nomor keamanan saya', 'My safety number')),
          ),
        );
      case GroupEncryptionState.waitingForKey:
        icon = Icons.hourglass_top_outlined;
        title = tr('Menunggu kunci', 'Waiting for the key');
        body = tr(
          'Grup ini terenkripsi, tetapi HP ini belum punya kuncinya. Minta anggota lain membuka aplikasi sekali; data baru dari HP ini ditahan sampai kunci tiba.',
          'This Group is encrypted but this phone has no key yet. Ask another member to open the app once. New data from this phone is held back until the key arrives.',
        );
        actions.add(
          TextButton(
            onPressed: _busy ? null : _refresh,
            child: Text(tr('Periksa lagi', 'Check again')),
          ),
        );
    }

    final notices = s.keyChanges
        .where((c) => widget.memberIds.contains(c.userId))
        .toList();

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: cs.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (_busy)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            body,
            style: text.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
          for (final c in notices)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.warning_amber_rounded, size: 18, color: cs.error),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      tr(
                        'Kunci keamanan ${widget.nameOf(c.userId)} berubah (HP baru atau instal ulang). Pastikan itu memang dia: ${c.newFingerprint}',
                        '${widget.nameOf(c.userId)}\'s security key changed (new phone or reinstall). Make sure it is really them: ${c.newFingerprint}',
                      ),
                      style: text.bodySmall?.copyWith(color: cs.error),
                    ),
                  ),
                ],
              ),
            ),
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(spacing: 8, children: actions),
          ],
        ],
      ),
    );
  }
}

/// A small lock for the chat bar that shows only while the Group is encrypted.
class GroupLockIcon extends StatelessWidget {
  final String groupId;
  const GroupLockIcon({super.key, required this.groupId});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: E2ee.changes,
      builder: (context, _, _) => FutureBuilder<bool>(
        key: ValueKey('lock_$groupId'),
        future: E2ee.isGroupEncrypted(groupId),
        builder: (context, snap) {
          if (snap.data != true) return const SizedBox.shrink();
          return IconButton(
            icon: const Icon(Icons.lock_outline),
            tooltip: tr('Terenkripsi end-to-end', 'End-to-end encrypted'),
            onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr(
                    'Chat dan data grup ini terenkripsi end-to-end. Data pribadi tidak pernah dikirim.',
                    'This Group\'s chat and data are end-to-end encrypted. Personal data is never uploaded.',
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

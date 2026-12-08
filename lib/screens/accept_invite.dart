import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/invite_link.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';

class AcceptInviteScreen extends StatefulWidget {
  /// A code that came in with an invite link; filled in for the person.
  final String? initialToken;

  const AcceptInviteScreen({Key? key, this.initialToken}) : super(key: key);

  @override
  _AcceptInviteScreenState createState() => _AcceptInviteScreenState();
}

class _AcceptInviteScreenState extends State<AcceptInviteScreen> {
  late final _controller = TextEditingController(
    text: widget.initialToken ?? '',
  );
  bool _loading = false;

  String _extractToken(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    if (uri != null) {
      final extracted = inviteTokenFrom(uri);
      if (extracted != null) return extracted;
    }
    return trimmed;
  }

  Future<void> _accept() async {
    final token = _extractToken(_controller.text);
    if (token.isEmpty) return;
    final userId = AuthService.instance.userId;
    if (userId.isEmpty || userId == 'local_user') {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                'Masuk ke akun terlebih dahulu untuk bergabung ke grup.',
                'Please sign in to an account before joining a group.',
              ),
            ),
          ),
        );
      }
      return;
    }

    setState(() => _loading = true);
    try {
      final member = await GroupService.instance.acceptInvite(token, userId);
      if (member == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Token invalid atau kadaluarsa',
                  'Invite code is invalid or expired',
                ),
              ),
            ),
          );
        }
      } else {
        await DBService.instance.insertGroupMember(member);

        try {
          await SyncService.instance.syncAll();
        } catch (_) {}

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr(
                  'Invite diterima. Anda sekarang anggota grup.',
                  'Invite accepted. You are now a group member.',
                ),
              ),
            ),
          );
          if (Navigator.of(context).canPop()) {
            Navigator.of(context).pop(true);
          } else {
            context.go('/home');
          }
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr('Gagal menerima invite: $e', 'Failed to accept invite: $e'),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text != null && text.isNotEmpty) {
      setState(() => _controller.text = _extractToken(text));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Gabung grup', 'Join group'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              IconBadge(Icons.group_add_outlined, color: cs.primary, size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  tr(
                    'Masukkan kode undangan yang kamu terima untuk bergabung ke grup keuangan.',
                    'Enter the invite code or link you received to join a shared group.',
                  ),
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _controller,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _loading ? null : _accept(),
            decoration: InputDecoration(
              labelText: tr('Kode undangan', 'Invite code'),
              prefixIcon: const Icon(Icons.vpn_key_outlined),
              suffixIcon: TextButton(
                onPressed: _paste,
                child: Text(tr('Tempel', 'Paste')),
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _loading ? null : _accept,
            child: _loading
                ? SizedBox(
                    height: 20,
                    width: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: cs.onSurface.withValues(alpha: 0.5),
                    ),
                  )
                : Text(tr('Gabung', 'Join')),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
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

  Future<void> _accept() async {
    final token = _controller.text.trim();
    if (token.isEmpty) return;
    setState(() => _loading = true);
    try {
      final userId = AuthService.instance.userId;
      print('🔑 Accept invite with userId: $userId');
      final member = await GroupService.instance.acceptInvite(token, userId);
      if (member == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Token invalid atau kadaluarsa')),
          );
        }
      } else {
        print(
          '✅ Invite accepted! groupId: ${member.groupId}, status: ${member.status}',
        );
        // Save accepted member to local DB
        await DBService.instance.insertGroupMember(member);

        // Trigger full sync to pull group data (name, accounts, etc.)
        try {
          await SyncService.instance.syncAll();
        } catch (_) {}

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Invite diterima. Anda sekarang anggota grup.'),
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
      print('❌ Accept invite error: $e');
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal menerima invite: $e')));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (text != null && text.isNotEmpty) {
      setState(() => _controller.text = text);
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
      appBar: AppBar(title: const Text('Gabung grup')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Row(
            children: [
              IconBadge(Icons.group_add_outlined, color: cs.primary, size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  'Masukkan kode undangan yang kamu terima untuk bergabung ke grup keuangan.',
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
              labelText: 'Kode undangan',
              prefixIcon: const Icon(Icons.vpn_key_outlined),
              suffixIcon: TextButton(
                onPressed: _paste,
                child: const Text('Tempel'),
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
                : const Text('Gabung'),
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';
import 'package:catatan_keuangan_pintar/services/db_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';

class AcceptInviteScreen extends StatefulWidget {
  const AcceptInviteScreen({Key? key}) : super(key: key);

  @override
  _AcceptInviteScreenState createState() => _AcceptInviteScreenState();
}

class _AcceptInviteScreenState extends State<AcceptInviteScreen> {
  final _controller = TextEditingController();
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
          Navigator.of(context).pop(true);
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
      setState(() => _loading = false);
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
        title: const Text('Terima Invite'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Tempel token invite di bawah ini dan tekan Terima.'),
            const SizedBox(height: 12),
            TextField(
              controller: _controller,
              decoration: const InputDecoration(
                labelText: 'Token invite',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            ElevatedButton(
              onPressed: _loading ? null : _accept,
              child: _loading
                  ? const SizedBox(
                      height: 16,
                      width: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Terima'),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:flutter/material.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Check and handle pending group invitations
class InvitationHandler {
  static Future<void> checkPendingInvitations(BuildContext context) async {
    try {
      final userId = AuthService.instance.userId;
      final client = Supabase.instance.client;

      // Get pending invitations for current user
      final invitations = await client
          .from('group_members')
          .select('*, groups!inner(name)')
          .eq('user_id', userId)
          .eq('status', 'invited');

      if (invitations.isEmpty) return;

      final List<Map<String, dynamic>> pendingInvites = (invitations as List)
          .cast<Map<String, dynamic>>();

      if (!context.mounted) return;

      // Show dialog for each pending invitation
      for (final invite in pendingInvites) {
        final groupName = invite['groups']?['name'] ?? 'Unknown Group';
        final memberId = invite['id'];
        final groupId = invite['group_id'];

        final accept = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            title: Text(tr('Undangan Grup', 'Group invitation')),
            content: Text(
              tr(
                'Anda diundang untuk bergabung dengan grup: $groupName\n\nTerima undangan?',
                'You are invited to join the group: $groupName\n\nAccept the invitation?',
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: Text(tr('Tolak', 'Decline')),
              ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: Text(tr('Terima', 'Accept')),
              ),
            ],
          ),
        );

        if (accept == true) {
          // Accept invitation
          await client
              .from('group_members')
              .update({
                'status': 'accepted',
                'joined_at': DateTime.now().toUtc().toIso8601String(),
              })
              .eq('id', memberId);

          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  tr(
                    '✅ Bergabung dengan grup $groupName',
                    '✅ Joined the group $groupName',
                  ),
                ),
              ),
            );
          }
        } else {
          // Reject invitation - mark as left
          await client
              .from('group_members')
              .update({
                'status': 'left',
                'deleted_at': DateTime.now().toUtc().toIso8601String(),
              })
              .eq('id', memberId);
        }

        if (!context.mounted) break;
      }
    } catch (e) {
      print('⚠️ Error checking invitations: $e');
    }
  }
}

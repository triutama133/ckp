import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:intl/intl.dart';
import 'dart:convert';

import 'package:catatan_keuangan_pintar/services/realtime_sync_service.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/widgets/ui.dart';
import 'package:catatan_keuangan_pintar/models/detected_transaction.dart';
import 'package:catatan_keuangan_pintar/services/notification_service.dart';
import 'package:catatan_keuangan_pintar/services/detected_transaction_service.dart';
import 'package:catatan_keuangan_pintar/services/quick_reply_notification_service.dart';
import 'package:catatan_keuangan_pintar/widgets/detected_tx_sheet.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/group_notification_text.dart';
import 'package:catatan_keuangan_pintar/services/group_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:catatan_keuangan_pintar/widgets/hint_widgets.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({Key? key}) : super(key: key);

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  bool _dailyInsights = false;
  bool _groupActivity = true;
  bool _quickChatNotification = false;
  bool _txReaderEnabled = false;
  bool _txReaderPermission = false;
  bool _txReaderSms = false;
  bool _loading = true;
  List<Map<String, dynamic>> _realtimeNotifs = [];
  RealtimeChannel? _channel;

  static const _keyDailyInsights = 'notify_daily_insights';

  Map<String, dynamic> _readData(dynamic raw) {
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is String && raw.isNotEmpty) {
      try {
        return Map<String, dynamic>.from(jsonDecode(raw));
      } catch (_) {}
    }
    return {};
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final quickEnabled = await QuickReplyNotificationService.instance
        .isEnabled();
    final txReaderEnabled = await DetectedTransactionService.instance
        .isEnabled();
    final txReaderPerm = await DetectedTransactionService.instance
        .isPermissionGranted();
    final txReaderSms = await DetectedTransactionService.instance
        .isSmsEnabled();
    await DetectedTransactionService.instance.syncFromNativeQueue();
    if (!mounted) return;
    setState(() {
      _dailyInsights = prefs.getBool(_keyDailyInsights) ?? false;
      _groupActivity =
          prefs.getBool(RealtimeSyncService.prefNotifyGroupActivity) ?? true;
      _quickChatNotification = quickEnabled;
      _txReaderEnabled = txReaderEnabled;
      _txReaderPermission = txReaderPerm;
      _txReaderSms = txReaderSms;
    });
    await _loadRealtimeNotifs();
    _subscribeRealtime();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  Future<void> _loadRealtimeNotifs() async {
    final uid = AuthService.instance.userId;
    if (uid.isEmpty || uid == 'local_user') return;
    try {
      final rows = await Supabase.instance.client
          .from('notifications')
          .select()
          .eq('user_id', uid)
          .order('created_at', ascending: false)
          .limit(50);
      if (!mounted) return;
      setState(() {
        _realtimeNotifs = rows
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      });
    } catch (_) {}
  }

  void _subscribeRealtime() {
    final uid = AuthService.instance.userId;
    if (uid.isEmpty || uid == 'local_user') return;
    _channel?.unsubscribe();
    _channel = Supabase.instance.client.channel('notifs:$uid');
    _channel!.onPostgresChanges(
      event: PostgresChangeEvent.insert,
      schema: 'public',
      table: 'notifications',
      filter: PostgresChangeFilter(
        type: PostgresChangeFilterType.eq,
        column: 'user_id',
        value: uid,
      ),
      callback: (payload) {
        final data = payload.newRecord;
        if (data.isEmpty || !mounted) return;
        setState(() {
          _realtimeNotifs = [
            Map<String, dynamic>.from(data),
            ..._realtimeNotifs,
          ];
        });
      },
    );
    _channel!.subscribe();
  }

  @override
  void dispose() {
    _channel?.unsubscribe();
    super.dispose();
  }

  Future<void> _toggleGroupActivity(bool value) async {
    setState(() => _groupActivity = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(RealtimeSyncService.prefNotifyGroupActivity, value);
  }

  Future<void> _toggleDailyInsights(bool value) async {
    setState(() => _dailyInsights = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_keyDailyInsights, value);
    if (value) {
      await SmartNotificationService.instance.scheduleDailyInsights();
      await SmartNotificationService.instance.showDailyInsight();
    } else {
      await SmartNotificationService.instance.cancelDailyInsights();
    }
  }

  Future<void> _toggleQuickChatNotification(bool value) async {
    setState(() => _quickChatNotification = value);
    await QuickReplyNotificationService.instance.setEnabled(value);
  }

  Future<void> _toggleTxReader(bool value) async {
    if (value) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(
            tr('Baca Notifikasi Transaksi', 'Transaction Notification Reader'),
          ),
          content: Text(
            tr(
              'CoinVlo membaca notifikasi dari aplikasi bank dan e-wallet yang dikenal '
                  '(mis. BCA, BRImo, Livin, GoPay, OVO, DANA) untuk menyarankan pencatatan. '
                  'Notifikasi aplikasi lain tidak dibaca.\n\n'
                  '• Semuanya diproses di HP ini, tidak pernah diunggah.\n'
                  '• OTP, kode verifikasi, dan promo diabaikan.\n'
                  '• Kamu yang memutuskan: tiap saran baru dicatat setelah kamu ketuk Simpan.\n'
                  '• Teks asli notifikasi dihapus setelah saran disimpan atau diabaikan.\n'
                  '• Bisa dimatikan kapan saja di sini atau di pengaturan Android.',
              'CoinVlo reads notifications from recognized bank and e-wallet apps '
                  '(e.g. BCA, BRImo, Livin, GoPay, OVO, DANA) to suggest entries. '
                  'Notifications from other apps are not read.\n\n'
                  '• Everything is processed on this phone and never uploaded.\n'
                  '• OTPs, verification codes and promos are ignored.\n'
                  '• You stay in control: a suggestion is only recorded after you tap Save.\n'
                  '• The original notification text is deleted once you save or dismiss a suggestion.\n'
                  '• You can turn it off any time here or in Android settings.',
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(tr('Batal', 'Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Aktifkan', 'Enable')),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }

    setState(() => _txReaderEnabled = value);
    await DetectedTransactionService.instance.setEnabled(value);
    if (value && !_txReaderPermission && mounted) {
      await DetectedTransactionService.instance.openPermissionSettings();
    }
    final granted = await DetectedTransactionService.instance
        .isPermissionGranted();
    if (mounted) {
      setState(() => _txReaderPermission = granted);
    }
  }

  Future<void> _sendTest() async {
    await SmartNotificationService.instance.showNotification(
      id: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title: tr('Notifikasi Aktif', 'Notifications Active'),
      body: tr(
        'Pengingat & saran pintar sudah siap.',
        'Reminders and smart insights are ready.',
      ),
    );
  }

  Future<void> _markRead(Map<String, dynamic> n) async {
    final id = n['id']?.toString();
    if (id == null || n['is_read'] == true) return;
    try {
      await Supabase.instance.client
          .from('notifications')
          .update({'is_read': true})
          .eq('id', id);
      if (mounted) setState(() => n['is_read'] = true);
    } catch (_) {}
  }

  Future<void> _respond(
    Map<String, dynamic> n,
    String memberId,
    String groupName, {
    required bool accept,
  }) async {
    try {
      await GroupService.instance.respondToInvite(memberId, accept: accept);
      await _markRead(n);
      if (accept) {
        try {
          await SyncService.instance.syncAll();
        } catch (_) {}
        await _loadRealtimeNotifs();
      }
      if (mounted && accept) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr('Bergabung ke $groupName', 'Joined $groupName')),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              accept
                  ? tr('Gagal menerima undangan', 'Failed to accept invite')
                  : tr('Gagal menolak undangan', 'Failed to decline invite'),
            ),
          ),
        );
      }
    }
  }

  IconData _iconFor(String? type) {
    switch (type) {
      case 'group_invite':
        return Icons.group_add_outlined;
      case 'chat':
        return Icons.chat_bubble_outline;
      case 'group_transaction_update':
        return Icons.receipt_long_outlined;
      default:
        return Icons.notifications_none;
    }
  }

  String _relative(String? iso) {
    final t = DateTime.tryParse(iso ?? '')?.toLocal();
    if (t == null) return '';
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(t.year, t.month, t.day);
    final diff = today.difference(day).inDays;
    if (diff == 0) return DateFormat('HH:mm').format(t);
    if (diff == 1) return tr('Kemarin', 'Yesterday');
    return formatLocalizedDate(t, 'd MMM');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;
    final f = context.finance;

    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(tr('Notifikasi', 'Notifications'))),
        body: ListView(
          padding: const EdgeInsets.all(16),
          physics: const NeverScrollableScrollPhysics(),
          children: const [
            Skeleton(height: 72),
            SizedBox(height: 8),
            Skeleton(height: 72),
            SizedBox(height: 8),
            Skeleton(height: 72),
          ],
        ),
      );
    }

    final notifs = _realtimeNotifs.take(20).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Notifikasi', 'Notifications')),
        actions: [
          HintIcon(
            title: tr('Panduan Notifikasi', 'Notifications Guide'),
            message: tr(
              'Notifikasi dibagi menjadi 2 jenis:\n\n'
                  '1. Notifikasi Grup: Undangan grup, aktivitas anggota, dll.\n'
                  '2. Pengingat: Insight harian otomatis tentang keuangan Anda.\n\n'
                  'Tips: Aktifkan "Insight Harian" untuk mendapat ringkasan keuangan setiap hari.',
              'Notifications are organized into 2 types:\n\n'
                  '1. Group Activity: Invites, member transactions, and messages.\n'
                  '2. Reminders: Automatic daily financial insights.\n\n'
                  'Tip: Enable "Daily insights" for a daily financial summary.',
            ),
            icon: Icons.help_outline,
          ),
          IconButton(
            tooltip: tr('Tandai semua dibaca', 'Mark all as read'),
            icon: const Icon(Icons.done_all),
            onPressed: () async {
              final uid = AuthService.instance.userId;
              if (uid.isEmpty || uid == 'local_user') return;
              try {
                await Supabase.instance.client
                    .from('notifications')
                    .update({'is_read': true})
                    .eq('user_id', uid);
                if (!mounted) return;
                setState(() {
                  for (final n in _realtimeNotifs) {
                    n['is_read'] = true;
                  }
                });
              } catch (_) {}
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          SectionHeader(tr('Aktivitas grup', 'Group activity')),
          if (notifs.isEmpty)
            AppCard(
              child: Row(
                children: [
                  const CoinVloIcon(
                    CoinVloIconKind.notifications,
                    inheritColor: true,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      tr('Belum ada notifikasi.', 'No notifications yet.'),
                    ),
                  ),
                ],
              ),
            )
          else
            for (final n in notifs) ...[
              Builder(
                builder: (context) {
                  final isRead = n['is_read'] == true;
                  final type = n['type']?.toString();
                  final data = _readData(n['data']);
                  final memberId = data['member_id']?.toString();
                  final groupName =
                      data['group_name']?.toString() ?? tr('Grup', 'Group');
                  final showInvite =
                      type == 'group_invite' && memberId != null && !isRead;
                  return AppCard(
                    onTap: () => _markRead(n),
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IconBadge(
                          _iconFor(type),
                          color: isRead ? cs.onSurfaceVariant : f.saving,
                          size: 40,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      GroupNotificationText.title(
                                        n['title']?.toString() ??
                                            tr('Notifikasi', 'Notification'),
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: tt.bodyLarge?.copyWith(
                                        fontWeight: isRead
                                            ? FontWeight.w500
                                            : FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    _relative(n['created_at']?.toString()),
                                    style: tt.labelSmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                  if (!isRead) ...[
                                    const SizedBox(width: 6),
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: cs.primary,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              Text(
                                GroupNotificationText.body(
                                  n['body']?.toString() ?? '',
                                ),
                                style: tt.bodyMedium?.copyWith(
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                              if (showInvite)
                                Padding(
                                  padding: const EdgeInsets.only(top: 10),
                                  child: Row(
                                    children: [
                                      OutlinedButton(
                                        onPressed: () => _respond(
                                          n,
                                          memberId,
                                          groupName,
                                          accept: false,
                                        ),
                                        style: OutlinedButton.styleFrom(
                                          minimumSize: const Size(0, 40),
                                        ),
                                        child: Text(tr('Tolak', 'Decline')),
                                      ),
                                      const SizedBox(width: 8),
                                      FilledButton(
                                        onPressed: () => _respond(
                                          n,
                                          memberId,
                                          groupName,
                                          accept: true,
                                        ),
                                        style: FilledButton.styleFrom(
                                          minimumSize: const Size(0, 40),
                                        ),
                                        child: Text(tr('Terima', 'Accept')),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
              const SizedBox(height: 8),
            ],
          const SizedBox(height: 16),
          SectionHeader(tr('Pengingat', 'Reminders')),
          AppCard(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                if (DetectedTransactionService
                    .instance
                    .isSupportedPlatform) ...[
                  SwitchListTile(
                    secondary: IconBadge(
                      Icons.document_scanner_outlined,
                      color: f.income,
                      size: 40,
                    ),
                    title: Text(
                      tr(
                        'Baca notifikasi transaksi',
                        'Transaction notification reader',
                      ),
                    ),
                    subtitle: Text(
                      _txReaderEnabled
                          ? (_txReaderPermission
                                ? tr(
                                    'Aktif — menyarankan pencatatan saat ada notifikasi bank/e-wallet',
                                    'Active — suggests entries when bank/e-wallet alerts arrive',
                                  )
                                : tr(
                                    'Butuh izin Notification Access — ketuk di bawah untuk membuka Pengaturan',
                                    'Needs Notification Access — tap below to open Android Settings',
                                  ))
                          : tr(
                              'Deteksi pembayaran GoPay/OVO/DANA/Bank secara lokal & pribadi',
                              'Detect bank & e-wallet payment alerts locally on device',
                            ),
                    ),
                    value: _txReaderEnabled,
                    onChanged: _toggleTxReader,
                  ),
                  if (_txReaderEnabled && !_txReaderPermission)
                    ListTile(
                      leading: const SizedBox(width: 40),
                      title: Text(
                        tr(
                          'Buka Izin Notification Access',
                          'Open Notification Access Settings',
                        ),
                        style: TextStyle(
                          color: cs.primary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: const Icon(Icons.open_in_new, size: 18),
                      onTap: () async {
                        await DetectedTransactionService.instance
                            .openPermissionSettings();
                      },
                    ),
                  if (_txReaderEnabled)
                    SwitchListTile(
                      secondary: const SizedBox(width: 40),
                      title: Text(tr('Termasuk SMS bank', 'Include bank SMS')),
                      subtitle: Text(
                        tr(
                          'Baca juga notifikasi SMS yang berisi nominal transaksi. Mati secara bawaan.',
                          'Also read SMS notifications that contain a transaction amount. Off by default.',
                        ),
                      ),
                      value: _txReaderSms,
                      onChanged: (v) async {
                        setState(() => _txReaderSms = v);
                        await DetectedTransactionService.instance.setSmsEnabled(
                          v,
                        );
                      },
                    ),
                  ValueListenableBuilder<List<DetectedTransaction>>(
                    valueListenable:
                        DetectedTransactionService.instance.pending,
                    builder: (context, items, _) {
                      if (items.isEmpty) return const SizedBox.shrink();
                      return ListTile(
                        leading: IconBadge(
                          Icons.inbox_outlined,
                          color: f.gold,
                          size: 40,
                        ),
                        title: Text(
                          tr(
                            'Saran transaksi menunggu (${items.length})',
                            'Pending transaction suggestions (${items.length})',
                          ),
                        ),
                        subtitle: Text(
                          tr(
                            'Ketuk untuk tinjau, ubah, atau simpan',
                            'Tap to review, edit, or save',
                          ),
                        ),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () => showDetectedTxInbox(context),
                      );
                    },
                  ),
                ],
                SwitchListTile(
                  secondary: IconBadge(
                    Icons.quickreply_outlined,
                    color: cs.primary,
                    size: 40,
                  ),
                  title: Text(
                    tr(
                      'Chat cepat di notifikasi',
                      'Quick-reply chat notification',
                    ),
                  ),
                  subtitle: Text(
                    tr(
                      'Balas notifikasi langsung seperti WhatsApp untuk mencatat transaksi atau tanya saldo',
                      'Reply straight from the notification shade like WhatsApp to log or query',
                    ),
                  ),
                  value: _quickChatNotification,
                  onChanged: _toggleQuickChatNotification,
                ),
                SwitchListTile(
                  secondary: IconBadge(
                    Icons.groups_outlined,
                    color: f.income,
                    size: 40,
                  ),
                  title: Text(tr('Aktivitas grup', 'Group activity')),
                  subtitle: Text(
                    tr(
                      'Beri tahu saat anggota mencatat transaksi atau mengirim pesan',
                      'Notify when members record transactions or send messages',
                    ),
                  ),
                  value: _groupActivity,
                  onChanged: _toggleGroupActivity,
                ),
                SwitchListTile(
                  secondary: IconBadge(
                    Icons.lightbulb_outline,
                    color: f.gold,
                    size: 40,
                  ),
                  title: Text(tr('Insight harian', 'Daily insights')),
                  subtitle: Text(
                    tr(
                      'Dapatkan ringkasan keuangan setiap hari',
                      'Get a daily financial summary',
                    ),
                  ),
                  value: _dailyInsights,
                  onChanged: _toggleDailyInsights,
                ),
                ListTile(
                  leading: IconBadge(
                    Icons.notifications_active_outlined,
                    color: f.saving,
                    size: 40,
                  ),
                  title: Text(
                    tr('Kirim notifikasi uji', 'Send test notification'),
                  ),
                  subtitle: Text(
                    tr(
                      'Pastikan notifikasi berfungsi',
                      'Verify notifications are working',
                    ),
                  ),
                  onTap: _sendTest,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 12, 4, 0),
            child: Text(
              tr(
                'Pengingat harian berjalan di background. Insight detail akan tampil saat aplikasi aktif.',
                'Daily reminders run in the background. Detailed insights appear when opening the app.',
              ),
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        ],
      ),
    );
  }
}

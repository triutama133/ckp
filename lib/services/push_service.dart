import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/group_notification_text.dart';
import 'package:catatan_keuangan_pintar/services/quick_reply_notification_service.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

class PushService {
  PushService._();
  static final PushService instance = PushService._();

  FlutterLocalNotificationsPlugin get _local =>
      QuickReplyNotificationService.instance.plugin;
  final AndroidNotificationChannel _channel = const AndroidNotificationChannel(
    'push_notifications',
    'Push Notifications',
    description: 'Notifikasi push',
    importance: Importance.high,
  );
  bool _initialized = false;
  StreamSubscription<String>? _tokenRefreshSub;
  StreamSubscription<AuthState>? _authStateSub;
  StreamSubscription<RemoteMessage>? _onMessageSub;
  StreamSubscription<RemoteMessage>? _onMessageOpenedSub;
  String? _lastKnownToken;

  /// Callback for when user taps a notification. The map contains the data payload.
  /// Typically includes 'group_id' for chat notifications.
  void Function(Map<String, dynamic> data)? onNotificationTap;

  /// Asks for notification permission on iOS once the user has passed the
  /// welcome, instead of throwing the system prompt at first launch. Does
  /// nothing if the question was already answered, or off iOS.
  Future<void> requestPermissionIfNeeded() async {
    if (!Platform.isIOS) return;
    try {
      final messaging = FirebaseMessaging.instance;
      final settings = await messaging.getNotificationSettings();
      if (settings.authorizationStatus == AuthorizationStatus.notDetermined) {
        await messaging.requestPermission(
          alert: true,
          badge: true,
          sound: true,
        );
      }
    } catch (e) {
      debugPrint('Notification permission request failed: $e');
    }
  }

  Future<void> initialize() async {
    if (_initialized) return;
    QuickReplyNotificationService.instance.onNonReplyTap = (response) async {
      _onLocalNotificationTap(response);
    };
    await QuickReplyNotificationService.instance.ensurePluginInitialized();

    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(_channel);

    final messaging = FirebaseMessaging.instance;
    // On iOS the system prompt is held back until the user has seen the
    // welcome (see requestPermissionIfNeeded); Android keeps asking here.
    if (!Platform.isIOS) {
      await messaging.requestPermission(alert: true, badge: true, sound: true);
    }
    await FirebaseMessaging.instance
        .setForegroundNotificationPresentationOptions(
          alert: true,
          badge: true,
          sound: true,
        );

    await _syncCurrentToken();

    _tokenRefreshSub?.cancel();
    _tokenRefreshSub = FirebaseMessaging.instance.onTokenRefresh.listen((
      token,
    ) async {
      _lastKnownToken = token;
      await _registerTokenIfAuthenticated(token);
    });

    _onMessageSub?.cancel();
    _onMessageSub = FirebaseMessaging.onMessage.listen((
      RemoteMessage message,
    ) async {
      final title = message.notification?.title ?? 'Notifikasi';
      final body =
          message.notification?.body ?? message.data['body']?.toString() ?? '';
      await _showLocal(
        GroupNotificationText.title(title),
        GroupNotificationText.body(body),
        data: message.data,
      );
    });

    _onMessageOpenedSub?.cancel();
    _onMessageOpenedSub = FirebaseMessaging.onMessageOpenedApp.listen((
      message,
    ) {
      debugPrint('🔔 Notification opened: ${message.messageId}');
      _handleNotificationTap(message.data);
    });

    // Handle notification that launched the app from terminated state
    final initialMessage = await FirebaseMessaging.instance.getInitialMessage();
    if (initialMessage != null) {
      debugPrint(
        '🔔 App launched from notification: ${initialMessage.messageId}',
      );
      _handleNotificationTap(initialMessage.data);
    }

    _authStateSub?.cancel();
    _authStateSub = Supabase.instance.client.auth.onAuthStateChange.listen((
      state,
    ) async {
      if (state.session?.user != null) {
        await _syncCurrentToken();
      } else {
        await _unregisterCurrentToken();
      }
    });

    _initialized = true;
  }

  Map<String, dynamic>? _pendingTap;

  /// Registers the tap handler. A tap that launched the app (before the UI
  /// existed) is delivered once the first screens are up.
  void setTapHandler(void Function(Map<String, dynamic> data) handler) {
    onNotificationTap = handler;
    final pending = _pendingTap;
    _pendingTap = null;
    if (pending != null) {
      Future<void>.delayed(
        const Duration(milliseconds: 1500),
        () => handler(pending),
      );
    }
  }

  void _handleNotificationTap(Map<String, dynamic> data) {
    if (data.isEmpty) return;
    debugPrint('🔔 Notification tap data: $data');
    final handler = onNotificationTap;
    if (handler == null) {
      _pendingTap = data;
      return;
    }
    handler(data);
  }

  /// Shows a local notification (used for realtime group activity).
  Future<void> showLocal(
    String title,
    String body, {
    Map<String, dynamic>? data,
    int? id,
  }) => _showLocal(title, body, data: data, id: id);

  void _onLocalNotificationTap(NotificationResponse response) {
    final payload = response.payload;
    if (payload == null || payload.isEmpty) return;
    try {
      final data = jsonDecode(payload) as Map<String, dynamic>;
      _handleNotificationTap(data);
    } catch (e) {
      debugPrint('⚠️ Failed to parse notification payload: $e');
    }
  }

  Future<void> _syncCurrentToken() async {
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null || token.isEmpty) return;
    _lastKnownToken = token;
    await _registerTokenIfAuthenticated(token);
  }

  Future<void> _registerTokenIfAuthenticated(String token) async {
    final uid = AuthService.instance.userId;
    if (uid.isEmpty || uid == 'local_user') return;
    await _registerToken(uid, token);
  }

  Future<void> _registerToken(String userId, String token) async {
    try {
      await Supabase.instance.client.from('device_tokens').upsert({
        'id': '${userId}_${token.length > 8 ? token.substring(0, 8) : token}',
        'user_id': userId,
        'token': token,
        'platform': 'mobile',
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      debugPrint('📲 FCM token registered for user=$userId');
    } catch (_) {}
  }

  Future<void> _unregisterCurrentToken() async {
    final token = _lastKnownToken;
    if (token == null || token.isEmpty) return;
    try {
      await Supabase.instance.client
          .from('device_tokens')
          .delete()
          .eq('token', token);
    } catch (_) {}
  }

  Future<void> sendPushToUser({
    required String userId,
    required String title,
    required String body,
  }) async {
    try {
      if (userId.isEmpty || title.isEmpty || body.isEmpty) return;

      // Ensure the access token is still valid before invoking Edge Function
      final session = Supabase.instance.client.auth.currentSession;
      if (session == null) {
        debugPrint('⚠️ send_push skipped: no active session');
        return;
      }
      if (session.isExpired) {
        debugPrint('🔄 send_push: refreshing expired session…');
        await Supabase.instance.client.auth.refreshSession();
      }

      final res = await Supabase.instance.client.functions.invoke(
        'send_push',
        method: HttpMethod.post,
        body: {'user_id': userId, 'title': title, 'body': body},
      );
      debugPrint(
        '📤 send_push ok user=$userId status=${res.status} data=${res.data}',
      );
    } on FunctionException catch (e) {
      debugPrint(
        '❌ send_push FunctionException user=$userId status=${e.status} details=${e.details}',
      );
    } catch (e) {
      debugPrint('❌ send_push unexpected user=$userId err=$e');
    }
  }

  Future<void> sendPushToUsers(List<Map<String, dynamic>> notifications) async {
    for (final n in notifications) {
      final uid = n['user_id']?.toString();
      final title = n['title']?.toString();
      final body = n['body']?.toString();
      if (uid == null || title == null || body == null) continue;
      await sendPushToUser(userId: uid, title: title, body: body);
    }
  }

  Future<void> _showLocal(
    String title,
    String body, {
    Map<String, dynamic>? data,
    int? id,
  }) async {
    final androidDetails = AndroidNotificationDetails(
      _channel.id,
      _channel.name,
      channelDescription: _channel.description,
      importance: Importance.high,
      priority: Priority.high,
    );
    const iosDetails = DarwinNotificationDetails();
    final details = NotificationDetails(
      android: androidDetails,
      iOS: iosDetails,
    );
    await _local.show(
      id ?? DateTime.now().millisecondsSinceEpoch ~/ 1000,
      title,
      body,
      details,
      payload: data != null ? jsonEncode(data) : null,
    );
  }
}

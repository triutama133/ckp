import 'dart:async';

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:catatan_keuangan_pintar/core/formatters.dart';
import 'package:catatan_keuangan_pintar/core/routing/app_router.dart';
import 'package:catatan_keuangan_pintar/services/active_space.dart';
import 'package:catatan_keuangan_pintar/services/cashflow_service.dart';
import 'package:catatan_keuangan_pintar/services/category_catalog.dart';
import 'package:catatan_keuangan_pintar/services/smart_suggestions_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

/// Synchronizes CoinVlo's live Safe-to-Spend & liquid cash snapshot to the
/// Android Home-Screen Widget (`CoinVloWidgetProvider`) and handles 1-tap
/// deep links into `/chat` and `/manual-transaction`.
class HomeWidgetService {
  HomeWidgetService._();
  static final HomeWidgetService instance = HomeWidgetService._();

  static const MethodChannel _channel = MethodChannel(
    'com.hanumapp.ckp/widget',
  );
  bool _initialized = false;

  bool get isSupportedPlatform =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    if (!isSupportedPlatform) return;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onLaunchRoute' && call.arguments is String) {
        _openRoute(call.arguments as String);
      }
    });

    try {
      final initialRoute = await _channel.invokeMethod<String>(
        'getInitialRoute',
      );
      if (initialRoute != null && initialRoute.isNotEmpty) {
        _openRoute(initialRoute);
      }
    } catch (_) {}

    unawaited(refreshFromLedger().catchError((_) {}));
  }

  static const _notInAppYet = {'/', '/login', '/register', '/forgot-password'};

  Future<void> _openRoute(String route) async {
    if (route != '/chat' && route != '/manual-transaction') return;
    // On a cold start the router is still on the splash / sign-in gate;
    // pushing now would be redirected to Login and the tap would be lost.
    // Wait until the app has reached the signed-in or guest area.
    for (var i = 0; i < 60; i++) {
      final path = AppRouter.router.routeInformationProvider.value.uri.path;
      if (!_notInAppYet.contains(path)) {
        AppRouter.router.push(route);
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
  }

  Future<void> refreshFromLedger({String? groupId}) async {
    try {
      final g = groupId ?? ActiveSpace.instance.groupId.value;
      // loadSnapshot pushes the result to the widget itself.
      await CashflowService.instance.loadSnapshot(groupId: g);
    } catch (_) {}
  }

  Future<void> syncSnapshot(CashflowInsightSnapshot snapshot) async {
    if (!isSupportedPlatform) return;
    final empty = snapshot.basis == SafeSpendBasis.empty;
    final dailyStr = empty
        ? tr('Atur akun / budget', 'Set account / budget')
        : tr(
            '${formatCurrency(snapshot.dailySafeToSpend)} / hr',
            '${formatCurrency(snapshot.dailySafeToSpend)} / day',
          );
    final subtitle = empty
        ? tr('Ketik di bawah untuk mulai', 'Type below to get started')
        : tr(
            'Gajian tgl ${snapshot.window.paydayDay} · Kas ${formatCurrency(snapshot.liquidCash)}',
            'Payday day ${snapshot.window.paydayDay} · Cash ${formatCurrency(snapshot.liquidCash)}',
          );

    final habits = await _habitButtons();

    try {
      await _channel.invokeMethod('updateWidget', {
        'titleLabel': tr('Aman jajan hari ini', 'Safe to spend today'),
        'dailySafeText': dailyStr,
        'subtitleText': subtitle,
        'inputHint': tr('Ketik: kopi 20rb', 'Type: coffee 15'),
        'habitsJson': jsonEncode(habits),
      });
    } catch (_) {}
  }

  /// Up to three things the user logs often, as `{label, text}`: the widget
  /// shows `label` on a button and sends `text` through the Chat parser when
  /// it is tapped.
  Future<List<Map<String, String>>> _habitButtons() async {
    try {
      final templates = await SmartSuggestionsService.instance
          .loadHabitTemplates(
            groupId: ActiveSpace.instance.groupId.value,
            limit: 3,
          );
      return [
        for (final t in templates)
          {'label': habitLabel(t), 'text': t.chatPhrase},
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Short enough for a third of the widget: "Kopi 20rb".
  @visibleForTesting
  static String habitLabel(HabitQuickTemplate t) {
    final desc = (t.description ?? '').trim();
    var topic = desc.isNotEmpty
        ? desc
        : ((t.category ?? '').isNotEmpty
              ? CategoryCatalog.displayName(t.category!)
              : tr('Catat', 'Add'));
    topic = _shortTopic(topic);
    final amt = SmartSuggestionsService.displayAmountLabel(
      t.amount,
      t.currency,
    );
    return '${t.isIncome ? '+' : ''}$topic $amt';
  }

  /// Keeps whole words that fit in about nine characters ("Makan & Minum" →
  /// "Makan"); a single long word is cut with an ellipsis.
  static String _shortTopic(String topic) {
    const max = 9;
    if (topic.length <= max) return topic;
    final words = topic.split(RegExp(r'\s+'));
    var out = '';
    for (final w in words) {
      final next = out.isEmpty ? w : '$out $w';
      if (next.length > max) break;
      out = next;
    }
    out = out.replaceAll(RegExp(r'\s*[&+/,-]\s*$'), '');
    if (out.isEmpty) return '${topic.substring(0, max - 1)}…';
    return out;
  }
}

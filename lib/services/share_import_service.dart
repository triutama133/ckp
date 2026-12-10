import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

enum SharedPayloadKind { image, text }

class SharedPayload {
  final SharedPayloadKind kind;
  final String value;

  const SharedPayload({required this.kind, required this.value});
}

/// Receives screenshots or forwarded texts shared to CoinVlo from other apps
/// (QRIS, bank transfer proofs, e-wallet receipts) via Android Share-Sheet.
class ShareImportService {
  ShareImportService._();
  static final ShareImportService instance = ShareImportService._();

  static const _channel = MethodChannel('com.hanumapp.ckp/share');
  final ValueNotifier<SharedPayload?> pending = ValueNotifier<SharedPayload?>(
    null,
  );
  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;

    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onShared') {
        _setFromMap(call.arguments);
      }
    });

    try {
      final initial = await _channel.invokeMethod<dynamic>('getInitialShare');
      if (initial != null) {
        _setFromMap(initial);
      }
    } catch (_) {
      // Non-Android / unit test environments safely ignore missing platform channel.
    }
  }

  SharedPayload? takePending() {
    final current = pending.value;
    if (current != null) pending.value = null;
    return current;
  }

  void _setFromMap(dynamic raw) {
    if (raw is! Map) return;
    final type = raw['type']?.toString();
    final value = raw['value']?.toString().trim() ?? '';
    if (value.isEmpty) return;
    if (type == 'image') {
      pending.value = SharedPayload(
        kind: SharedPayloadKind.image,
        value: value,
      );
    } else if (type == 'text') {
      pending.value = SharedPayload(kind: SharedPayloadKind.text, value: value);
    }
  }

  @visibleForTesting
  void injectForTest(SharedPayload payload) {
    pending.value = payload;
  }
}

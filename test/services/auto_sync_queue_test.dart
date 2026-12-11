import 'package:catatan_keuangan_pintar/services/auto_sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('queued messages survive an app restart for the same person', () async {
    final svc = AutoSyncService.instance;
    svc.debugEnqueue('messages', {'id': 'm1', 'text': 'hi', 'user_id': 'u1'});
    await svc.debugRestart(userId: 'u1');
    expect(svc.pendingSyncCount, 1);
  });

  test('another person logging in does not inherit the queue', () async {
    final svc = AutoSyncService.instance;
    svc.debugEnqueue('messages', {'id': 'm2', 'text': 'x', 'user_id': 'u1'});
    await svc.debugRestart(userId: 'u2');
    expect(svc.pendingSyncCount, 0);
    // and it is gone from disk too
    await svc.debugRestart(userId: 'u1');
    expect(svc.pendingSyncCount, 0);
  });
}

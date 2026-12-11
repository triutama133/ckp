import 'package:catatan_keuangan_pintar/services/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  bool apply(String strategy, int local, int remote) =>
      SyncService.shouldApplyRemote(
        strategy: strategy,
        localUpdatedAt: local,
        remoteUpdatedAt: remote,
      );

  test('remote_wins always takes the cloud copy', () {
    expect(apply('remote_wins', 200, 100), isTrue);
    expect(apply('remote_wins', 100, 200), isTrue);
  });

  test('local_wins never replaces the local copy', () {
    expect(apply('local_wins', 100, 200), isFalse);
    expect(apply('local_wins', 200, 100), isFalse);
  });

  test('last_write_wins keeps the newer copy; a tie takes the cloud', () {
    expect(apply('last_write_wins', 100, 200), isTrue);
    expect(apply('last_write_wins', 200, 100), isFalse);
    expect(apply('last_write_wins', 150, 150), isTrue);
  });

  test('an unknown strategy behaves like last_write_wins', () {
    expect(apply('something_else', 200, 100), isFalse);
    expect(apply('something_else', 100, 200), isTrue);
  });
}

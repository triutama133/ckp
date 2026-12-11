import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Where keys live on the phone. The real one is the iOS Keychain / Android
/// Keystore; tests use memory.
abstract class E2eeKeyStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
  Future<List<String>> keys();
}

class SecureE2eeKeyStore implements E2eeKeyStore {
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _storage.delete(key: key);

  @override
  Future<List<String>> keys() async => (await _storage.readAll()).keys.toList();
}

class MemoryE2eeKeyStore implements E2eeKeyStore {
  final Map<String, String> _map = {};

  @override
  Future<String?> read(String key) async => _map[key];

  @override
  Future<void> write(String key, String value) async => _map[key] = value;

  @override
  Future<void> delete(String key) async => _map.remove(key);

  @override
  Future<List<String>> keys() async => _map.keys.toList();
}

/// Keeps each account's keys apart on a shared phone: signing out and into a
/// different account must never reuse the first account's identity.
class ScopedE2eeKeyStore implements E2eeKeyStore {
  final E2eeKeyStore inner;
  final String _prefix;

  ScopedE2eeKeyStore(this.inner, String userId) : _prefix = 'u_$userId.';

  @override
  Future<String?> read(String key) => inner.read('$_prefix$key');

  @override
  Future<void> write(String key, String value) =>
      inner.write('$_prefix$key', value);

  @override
  Future<void> delete(String key) => inner.delete('$_prefix$key');

  @override
  Future<List<String>> keys() async => [
    for (final k in await inner.keys())
      if (k.startsWith(_prefix)) k.substring(_prefix.length),
  ];
}

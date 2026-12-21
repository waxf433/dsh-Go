import 'package:dsh_app/pets/lite_pet_api_secret.dart';
import 'package:dsh_app/secrets/secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

class _MemorySecureStorage extends AppSecureStorage {
  final values = <String, String>{};

  @override
  Future<String?> read({required String key}) async => values[key];

  @override
  Future<void> write({required String key, required String? value}) async {
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
  }

  @override
  Future<void> delete({required String key}) async => values.remove(key);
}

void main() {
  test('pet API secret reads, writes and clears through injected secure storage', () async {
    final storage = _MemorySecureStorage();
    final store = LitePetApiSecretStore(storage);
    expect(await store.read(), isNull);
    await store.write('secret-value');
    expect(await store.read(), 'secret-value');
    expect(storage.values.keys, [LitePetApiSecretStore.storageKey]);
    await store.clear();
    expect(await store.read(), isNull);
  });
}

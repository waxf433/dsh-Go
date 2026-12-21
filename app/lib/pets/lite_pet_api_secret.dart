import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../secrets/secure_storage.dart';

/// Pet API credentials stay out of SharedPreferences and preference backups.
class LitePetApiSecretStore {
  const LitePetApiSecretStore([this._storage = const AppSecureStorage()]);

  static const storageKey = 'lite_pet.api_key';
  final AppSecureStorage _storage;

  Future<String?> read() => _storage.read(key: storageKey);
  Future<void> write(String value) => _storage.write(key: storageKey, value: value);
  Future<void> clear() => _storage.delete(key: storageKey);
}

final litePetApiSecretStoreProvider = Provider<LitePetApiSecretStore>((ref) => const LitePetApiSecretStore());

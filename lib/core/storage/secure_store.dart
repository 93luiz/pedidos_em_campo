import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Único ponto de acesso a segredos (data-model.md, "Fora do banco").
///
/// Guarda a API key copiada do build e a sessão (`access_token`, `expires_at`,
/// `user`). Nada daqui é registrado em log.
class SecureStore {
  SecureStore([FlutterSecureStorage? storage])
    : _storage = storage ?? const FlutterSecureStorage();

  static const apiKeyKey = 'api_key';
  static const sessionKey = 'session';

  final FlutterSecureStorage _storage;
  String? _apiKeyCache;

  Future<String?> readApiKey() async =>
      _apiKeyCache ??= await _storage.read(key: apiKeyKey);

  Future<void> writeApiKey(String value) async {
    await _storage.write(key: apiKeyKey, value: value);
    _apiKeyCache = value;
  }

  /// Sessão como JSON decodificado; `null` se ausente ou ilegível.
  Future<Map<String, dynamic>?> readSession() async {
    final raw = await _storage.read(key: sessionKey);
    if (raw == null) return null;
    try {
      final decoded = jsonDecode(raw);
      return decoded is Map<String, dynamic> ? decoded : null;
    } on FormatException {
      return null;
    }
  }

  Future<void> writeSession(Map<String, dynamic> session) =>
      _storage.write(key: sessionKey, value: jsonEncode(session));

  /// Apaga só a sessão; a API key, o banco e a fila ficam (princípio II).
  Future<void> deleteSession() => _storage.delete(key: sessionKey);

  Future<String?> readAccessToken() async {
    final token = (await readSession())?['access_token'];
    return token is String && token.isNotEmpty ? token : null;
  }
}

final secureStoreProvider = Provider<SecureStore>((ref) => SecureStore());

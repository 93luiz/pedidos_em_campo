import 'package:dio/dio.dart';

import '../storage/secure_store.dart';

/// Envia `X-Api-Key` em toda requisição (contracts/api.md).
class ApiKeyInterceptor extends Interceptor {
  ApiKeyInterceptor(this._store);

  final SecureStore _store;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final key = await _store.readApiKey();
    if (key != null && key.isNotEmpty) options.headers['X-Api-Key'] = key;
    handler.next(options);
  }
}

/// Envia `Authorization: Bearer` somente quando há sessão guardada.
class AuthInterceptor extends Interceptor {
  AuthInterceptor(this._store);

  final SecureStore _store;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    final token = await _store.readAccessToken();
    if (token != null) options.headers['Authorization'] = 'Bearer $token';
    handler.next(options);
  }
}

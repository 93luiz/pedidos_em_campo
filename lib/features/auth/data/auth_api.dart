import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/network/dio_provider.dart';
import '../domain/session.dart';

/// `POST /auth/login` e `POST /auth/logout` (contracts/api.md).
class AuthApi {
  AuthApi(this._dio);

  final Dio _dio;

  /// Lança [ApiFailure] em qualquer erro.
  Future<Session> login({required String email, required String password}) =>
      guardApi(() async {
        final response = await _dio.post<Object?>(
          '/auth/login',
          data: {'email': email, 'password': password},
        );
        return Session.fromJson(parseData(response.data));
      });

  Future<void> logout() => guardApi(() => _dio.post<Object?>('/auth/logout'));
}

final authApiProvider = Provider<AuthApi>(
  (ref) => AuthApi(ref.watch(dioProvider)),
);

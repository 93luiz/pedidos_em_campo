import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../storage/secure_store.dart';
import 'interceptors.dart';
import 'unauthorized_interceptor.dart';

/// Cliente HTTP único. Sem `LogInterceptor`: headers e corpos nunca vão para log.
final dioProvider = Provider<Dio>((ref) {
  final config = ref.watch(appConfigProvider);
  final store = ref.watch(secureStoreProvider);
  final dio = Dio(
    BaseOptions(
      baseUrl: config.apiRoot,
      connectTimeout: const Duration(seconds: 10),
      sendTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 20),
      headers: const {'Accept': 'application/json'},
    ),
  );
  dio.interceptors.addAll([
    ApiKeyInterceptor(store),
    AuthInterceptor(store),
    // Apaga só a sessão; banco e fila ficam intactos (princípio II).
    UnauthorizedInterceptor(onUnauthorized: store.deleteSession),
  ]);
  ref.onDispose(dio.close);
  return dio;
});

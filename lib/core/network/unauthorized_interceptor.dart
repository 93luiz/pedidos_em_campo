import 'package:dio/dio.dart';

import 'api_failure.dart';

/// Avisa o app quando uma rota autenticada responde 401.
///
/// O 401 do login significa credencial inválida (E27/E16), não sessão
/// expirada, por isso é ignorado aqui.
class UnauthorizedInterceptor extends Interceptor {
  UnauthorizedInterceptor({required this.onUnauthorized});

  final Future<void> Function() onUnauthorized;

  @override
  Future<void> onError(
    DioException err,
    ErrorInterceptorHandler handler,
  ) async {
    if (err.response?.statusCode == 401 &&
        !isLoginPath(err.requestOptions.path)) {
      await onUnauthorized();
    }
    handler.next(err);
  }
}

import 'package:dio/dio.dart';

/// Falhas da API já traduzidas para o app (contracts/api.md, "Mapeamento de erros").
sealed class ApiFailure implements Exception {
  const ApiFailure(this.message);

  /// Mensagem pronta para a interface, em pt-BR.
  final String message;

  /// Falhas que o processador da fila deve tentar de novo com backoff.
  bool get isTransient => false;

  @override
  String toString() => '$runtimeType: $message';
}

/// Sem resposta: sem conexão, DNS, timeout.
final class NetworkFailure extends ApiFailure {
  const NetworkFailure()
    : super('Sem conexão com o servidor. Tente novamente mais tarde.');

  @override
  bool get isTransient => true;
}

/// 5xx ou resposta inesperada.
final class ServerFailure extends ApiFailure {
  const ServerFailure(this.statusCode)
    : super('O servidor está com problemas. Tente novamente mais tarde.');

  final int? statusCode;

  @override
  bool get isTransient => true;
}

/// 429: limite de tentativas; `retryAfter` vem do header `Retry-After`.
final class RateLimitedFailure extends ApiFailure {
  RateLimitedFailure(this.retryAfter)
    : super(
        retryAfter == null
            ? 'Muitas tentativas. Aguarde um pouco e tente novamente.'
            : 'Muitas tentativas. Tente novamente em '
                  '${retryAfter.inSeconds} s.',
      );

  final Duration? retryAfter;

  @override
  bool get isTransient => true;
}

/// 401 no login: credenciais (E27) ou chave (E16) inválidas.
final class InvalidCredentialsFailure extends ApiFailure {
  const InvalidCredentialsFailure(super.message);
}

/// 401 em rota autenticada: sessão expirada ou revogada.
final class UnauthorizedFailure extends ApiFailure {
  const UnauthorizedFailure()
    : super('Sua sessão expirou. Entre novamente para continuar.');
}

/// 403 (E36): sem permissão para a ação.
final class ForbiddenFailure extends ApiFailure {
  const ForbiddenFailure(super.message);
}

/// 404 (E33): registro não existe mais no servidor.
final class NotFoundFailure extends ApiFailure {
  const NotFoundFailure(super.message);
}

/// 409 (E34/E35): versão desatualizada; o corpo não traz a versão do servidor.
final class ConflictFailure extends ApiFailure {
  const ConflictFailure(super.message);
}

/// 422 (E12) ou outro 4xx de dado inválido, com erros por campo.
final class ValidationFailure extends ApiFailure {
  const ValidationFailure(super.message, [this.errors = const {}]);

  final Map<String, List<String>> errors;
}

const _loginPath = '/auth/login';

/// Traduz um [DioException] em [ApiFailure] sem expor headers nem corpo da requisição.
ApiFailure mapDioException(DioException error) {
  final response = error.response;
  if (response == null) return const NetworkFailure();

  final status = response.statusCode ?? 0;
  final body = response.data;
  final serverMessage = body is Map && body['message'] is String
      ? body['message'] as String
      : null;

  switch (status) {
    case 401 when isLoginPath(error.requestOptions.path):
      return InvalidCredentialsFailure(
        serverMessage ?? 'E-mail ou senha inválidos.',
      );
    case 401:
      return const UnauthorizedFailure();
    case 403:
      return ForbiddenFailure(
        serverMessage ?? 'Você não tem permissão para esta ação.',
      );
    case 404:
      return NotFoundFailure(
        serverMessage ?? 'Registro não encontrado no servidor.',
      );
    case 409:
      return ConflictFailure(
        serverMessage ?? 'O pedido foi alterado por outra pessoa.',
      );
    case 429:
      return RateLimitedFailure(_retryAfter(response.headers));
    case >= 500:
      return ServerFailure(status);
    case >= 400:
      return ValidationFailure(
        serverMessage ?? 'Dados inválidos.',
        _fieldErrors(body),
      );
    default:
      return ServerFailure(status);
  }
}

bool isLoginPath(String path) => path.endsWith(_loginPath);

Duration? _retryAfter(Headers headers) {
  final value = int.tryParse(headers.value('retry-after')?.trim() ?? '');
  return value == null || value < 0 ? null : Duration(seconds: value);
}

Map<String, List<String>> _fieldErrors(Object? body) {
  final errors = body is Map ? body['errors'] : null;
  if (errors is! Map) return const {};
  return {
    for (final entry in errors.entries)
      entry.key.toString(): entry.value is List
          ? [for (final message in entry.value as List) message.toString()]
          : [entry.value.toString()],
  };
}

/// Executa uma chamada à API garantindo que qualquer erro saia como [ApiFailure].
///
/// Resposta fora do contrato (JSON inesperado) vira [ServerFailure].
Future<T> guardApi<T>(Future<T> Function() call) async {
  try {
    return await call();
  } on DioException catch (error) {
    throw mapDioException(error);
  } on FormatException {
    throw const ServerFailure(null);
  } on TypeError {
    throw const ServerFailure(null);
  }
}

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/network/api_failure.dart';
import 'package:pedidos_em_campo/core/network/interceptors.dart';
import 'package:pedidos_em_campo/core/network/unauthorized_interceptor.dart';
import 'package:pedidos_em_campo/core/storage/secure_store.dart';

import '../../helpers/fake_http_adapter.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SecureStore store;
  late FakeHttpAdapter adapter;
  late Dio dio;
  late int unauthorizedCalls;
  late int nextStatus;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({SecureStore.apiKeyKey: 'k-1'});
    store = SecureStore();
    unauthorizedCalls = 0;
    nextStatus = 200;
    adapter = FakeHttpAdapter(
      (_) => (nextStatus, {'status': nextStatus, 'message': 'msg'}, const {}),
    );
    dio = Dio(BaseOptions(baseUrl: 'https://api.test/api/v1'))
      ..httpClientAdapter = adapter
      ..interceptors.addAll([
        ApiKeyInterceptor(store),
        AuthInterceptor(store),
        UnauthorizedInterceptor(
          onUnauthorized: () async {
            unauthorizedCalls++;
            await store.deleteSession();
          },
        ),
      ]);
  });

  Future<void> saveSession() => store.writeSession({
    'access_token': 'tok-1',
    'expires_at': '2026-12-08T20:00:00Z',
    'user': {'uuid': 'u1', 'name': 'Bia', 'email': 'b@x', 'type': 'seller'},
  });

  test('R1: X-Api-Key em toda requisição', () async {
    await dio.get<Object?>('/orders');
    await dio.post<Object?>('/auth/login', data: {'email': 'a'});

    expect(adapter.requests, hasLength(2));
    for (final request in adapter.requests) {
      expect(request.headers['X-Api-Key'], 'k-1');
    }
  });

  test('R1: Bearer só com sessão', () async {
    await dio.get<Object?>('/orders');
    expect(adapter.requests.last.headers.containsKey('Authorization'), isFalse);

    await saveSession();
    await dio.get<Object?>('/orders');
    expect(adapter.requests.last.headers['Authorization'], 'Bearer tok-1');
  });

  test('R2: 401 fora do login chama onUnauthorized', () async {
    await saveSession();
    nextStatus = 401;

    await expectLater(
      dio.get<Object?>('/orders'),
      throwsA(isA<DioException>()),
    );

    expect(unauthorizedCalls, 1);
    expect(await store.readSession(), isNull);
    expect(await store.readApiKey(), 'k-1');
  });

  test('R1: 401 no login não expira a sessão', () async {
    await saveSession();
    nextStatus = 401;

    final error = await dio
        .post<Object?>('/auth/login')
        .then<DioException?>(
          (_) => null,
          onError: (Object e) => e as DioException,
        );

    expect(unauthorizedCalls, 0);
    expect(await store.readSession(), isNotNull);
    expect(mapDioException(error!), isA<InvalidCredentialsFailure>());
  });

  group('mapDioException', () {
    Future<ApiFailure> failureFor(
      int status, {
      Object? body,
      Map<String, List<String>> headers = const {},
    }) async {
      adapter = FakeHttpAdapter((_) => (status, body, headers));
      dio.httpClientAdapter = adapter;
      try {
        await dio.get<Object?>('/orders/x');
      } on DioException catch (e) {
        return mapDioException(e);
      }
      fail('esperava erro HTTP $status');
    }

    test('R6: 429 lê Retry-After', () async {
      final failure = await failureFor(
        429,
        headers: {
          'retry-after': ['42'],
        },
      );
      expect(failure, isA<RateLimitedFailure>());
      expect(
        (failure as RateLimitedFailure).retryAfter,
        const Duration(seconds: 42),
      );
      expect(failure.isTransient, isTrue);
    });

    test('R8: 409 vira ConflictFailure com a mensagem do servidor', () async {
      final failure = await failureFor(
        409,
        body: {'status': 409, 'message': 'Versão desatualizada'},
      );
      expect(failure, isA<ConflictFailure>());
      expect(failure.message, 'Versão desatualizada');
    });

    test('R6: 422 traz erros por campo', () async {
      final failure = await failureFor(
        422,
        body: {
          'status': 422,
          'message': 'Validação falhou',
          'errors': {
            'items.0.product_uuid': ['Produto inativo'],
          },
        },
      );
      expect(failure, isA<ValidationFailure>());
      expect((failure as ValidationFailure).errors['items.0.product_uuid'], [
        'Produto inativo',
      ]);
    });

    test('R6: 5xx e falta de rede são transitórios', () async {
      expect((await failureFor(503)).isTransient, isTrue);
      expect(
        mapDioException(
          DioException.connectionError(
            requestOptions: RequestOptions(path: '/orders'),
            reason: 'offline',
          ),
        ),
        isA<NetworkFailure>(),
      );
    });

    test('R6: 403 e 404 não são transitórios', () async {
      expect(await failureFor(403), isA<ForbiddenFailure>());
      expect((await failureFor(404)).isTransient, isFalse);
    });
  });
}

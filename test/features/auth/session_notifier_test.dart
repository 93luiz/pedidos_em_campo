import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/config/app_config.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_failure.dart';
import 'package:pedidos_em_campo/core/network/dio_provider.dart';
import 'package:pedidos_em_campo/core/storage/secure_store.dart';
import 'package:pedidos_em_campo/core/utils/clock.dart';
import 'package:pedidos_em_campo/features/auth/domain/session.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';

import '../../helpers/fake_http_adapter.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late SecureStore store;
  late ProviderContainer container;
  late (int, Object?, Map<String, List<String>>) Function(RequestOptions)
  respond;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({SecureStore.apiKeyKey: 'k-1'});
    db = createTestDatabase();
    store = SecureStore();
    respond = (_) => (200, envelope(loginJson()), const {});
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appConfigProvider.overrideWithValue(
          const AppConfig(apiBaseUrl: 'https://api.test', apiKey: 'k-1'),
        ),
        secureStoreProvider.overrideWithValue(store),
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => DateTime.utc(2026, 12, 8, 18)),
      ],
    );
    // Dio real (com interceptors), respondendo sem rede.
    container.read(dioProvider).httpClientAdapter = FakeHttpAdapter(
      (options) => respond(options),
    );
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  Future<SessionState> restored() async {
    container.read(sessionProvider);
    for (var i = 0; i < 50; i++) {
      final state = container.read(sessionProvider);
      if (state is! SessionUnknown) return state;
      await Future<void>.delayed(Duration.zero);
    }
    fail('a sessão não foi restaurada');
  }

  Future<ApiFailure?> login() => container
      .read(sessionProvider.notifier)
      .login(email: ' bia@exemplo.com ', password: 'segredo');

  test('R1: login válido autentica e guarda a sessão', () async {
    expect(await restored(), isA<Unauthenticated>());

    expect(await login(), isNull);

    final state = container.read(sessionProvider);
    expect(state, isA<Authenticated>());
    expect((state as Authenticated).user.email, 'bia@exemplo.com');
    expect(await store.readAccessToken(), 'tok-1');
  });

  test('R1: credenciais inválidas mostram a mensagem do servidor', () async {
    await restored();
    respond = (_) => (
      401,
      {'status': 401, 'message': 'E-mail ou senha inválidos.'},
      const {},
    );

    final failure = await login();

    expect(failure, isA<InvalidCredentialsFailure>());
    expect(failure!.message, 'E-mail ou senha inválidos.');
    expect(container.read(sessionProvider), isA<Unauthenticated>());
  });

  test('R1: 429 informa o tempo de espera', () async {
    await restored();
    respond = (_) => (
      429,
      {'status': 429, 'message': 'Muitas tentativas.'},
      {
        'retry-after': ['37'],
      },
    );

    final failure = await login();

    expect(failure, isA<RateLimitedFailure>());
    expect(
      (failure! as RateLimitedFailure).retryAfter,
      const Duration(seconds: 37),
    );
    expect(failure.message, contains('37 s'));
  });

  test('R2: expire limpa só a sessão e preserva pedidos e fila', () async {
    await restored();
    await login();
    await insertTestOrder(db);
    await db
        .into(db.syncQueue)
        .insert(
          SyncQueueCompanion.insert(
            orderId: 'local-1',
            userUuid: 'user-1',
            operation: 'create',
            payload: '{}',
            createdAt: DateTime.utc(2026, 12, 8),
          ),
        );

    // 401 numa rota autenticada passa pelo interceptor real.
    respond = (_) =>
        (401, {'status': 401, 'message': 'Unauthenticated.'}, const {});
    await expectLater(
      container.read(dioProvider).get<Object?>('/orders'),
      throwsA(isA<DioException>()),
    );

    final state = container.read(sessionProvider);
    expect(state, isA<Unauthenticated>());
    expect((state as Unauthenticated).reason, SessionEndReason.expired);
    expect(await store.readSession(), isNull);
    expect(await store.readApiKey(), 'k-1');
    expect(await db.select(db.orders).get(), hasLength(1));
    expect(await db.select(db.syncQueue).get(), hasLength(1));
  });

  test('R1: logout sai mesmo sem conexão', () async {
    await restored();
    await login();
    respond = (_) => throw DioException.connectionError(
      requestOptions: RequestOptions(path: '/auth/logout'),
      reason: 'offline',
    );

    await container.read(sessionProvider.notifier).logout();

    final state = container.read(sessionProvider);
    expect((state as Unauthenticated).reason, SessionEndReason.loggedOut);
    expect(await store.readSession(), isNull);
  });
}

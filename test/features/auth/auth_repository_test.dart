import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/network/api_failure.dart';
import 'package:pedidos_em_campo/core/storage/secure_store.dart';
import 'package:pedidos_em_campo/features/auth/data/auth_api.dart';
import 'package:pedidos_em_campo/features/auth/data/auth_repository.dart';
import 'package:pedidos_em_campo/features/auth/domain/session.dart';

import '../../helpers/fixtures.dart';

class _MockAuthApi extends Mock implements AuthApi {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _MockAuthApi api;
  late SecureStore store;
  late DateTime now;
  late AuthRepository repository;

  // Expira às 23:30 UTC de 08/12/2026.
  final session = Session.fromJson(
    loginJson(expiresAt: '2026-12-08T20:30:00-03:00'),
  );

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({SecureStore.apiKeyKey: 'k-1'});
    api = _MockAuthApi();
    store = SecureStore();
    now = DateTime.utc(2026, 12, 8, 18);
    repository = AuthRepository(api, store, () => now);
  });

  test('R1: login grava sessão no secure storage', () async {
    when(() => api.login(email: 'bia@exemplo.com', password: 'segredo'))
        .thenAnswer((_) async => session);

    final result = await repository.login(
      email: 'bia@exemplo.com',
      password: 'segredo',
    );

    expect(result.user.uuid, 'user-1');
    expect(await store.readAccessToken(), 'tok-1');
    expect(await store.readApiKey(), 'k-1');
  });

  test('R1: credencial inválida não grava sessão', () async {
    when(
      () => api.login(
        email: any(named: 'email'),
        password: any(named: 'password'),
      ),
    ).thenThrow(const InvalidCredentialsFailure('E-mail ou senha inválidos.'));

    await expectLater(
      repository.login(email: 'bia@exemplo.com', password: 'errada'),
      throwsA(isA<InvalidCredentialsFailure>()),
    );
    expect(await store.readSession(), isNull);
  });

  test('R1: sessão válida no boot entra mesmo offline', () async {
    await store.writeSession(session.toJson());

    final state = await repository.restore();

    expect(state, isA<Authenticated>());
    expect((state as Authenticated).user.name, 'Bia Vendedora');
    verifyZeroInteractions(api);
  });

  test('R2: sessão vencida no boot é apagada', () async {
    await store.writeSession(session.toJson());
    now = DateTime.utc(2026, 12, 9, 1);

    final state = await repository.restore();

    expect(state, isA<Unauthenticated>());
    expect((state as Unauthenticated).reason, SessionEndReason.expired);
    expect(await store.readSession(), isNull);
    expect(await store.readApiKey(), 'k-1');
  });

  test('R1: sem sessão guardada vai ao login sem motivo', () async {
    final state = await repository.restore();

    expect(state, isA<Unauthenticated>());
    expect((state as Unauthenticated).reason, isNull);
  });

  test('R1: logout falhando na API ainda apaga a sessão', () async {
    await store.writeSession(session.toJson());
    when(() => api.logout()).thenThrow(const NetworkFailure());

    await repository.logout();

    expect(await store.readSession(), isNull);
    expect(await store.readApiKey(), 'k-1');
  });
}

import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/config/app_config.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_failure.dart';
import 'package:pedidos_em_campo/core/network/dio_provider.dart';
import 'package:pedidos_em_campo/core/storage/secure_store.dart';
import 'package:pedidos_em_campo/core/utils/clock.dart';
import 'package:pedidos_em_campo/features/auth/domain/session.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';
import 'package:pedidos_em_campo/features/orders/data/mappers.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_dao.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_draft.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/sync/data/sync_queue_dao.dart';
import 'package:pedidos_em_campo/features/sync/domain/backoff.dart';
import 'package:pedidos_em_campo/features/sync/domain/sync_error.dart';
import 'package:pedidos_em_campo/features/sync/domain/sync_operation.dart';
import 'package:pedidos_em_campo/features/sync/domain/sync_processor.dart';

import '../../helpers/fake_http_adapter.dart';
import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_database.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

final now = DateTime.utc(2026, 12, 8, 15);

OrderDraft draft({String customer = 'cust-1', int quantity = 2}) => OrderDraft(
  customer: DraftCustomer(
    uuid: customer,
    name: 'Cliente $customer',
    document: 'doc',
  ),
  lines: [
    DraftLine(
      productUuid: 'prod-1',
      productName: 'Café Torrado 500g',
      unitPriceCents: 1890,
      quantity: quantity,
    ),
  ],
);

ServerOrder server({
  String uuid = 'srv-1',
  int version = 1,
  String status = 'draft',
  String total = '37.80',
}) => ServerOrder.fromJson(
  orderJson(uuid: uuid, version: version, status: status, total: total),
);

void main() {
  setUpAll(() {
    registerFallbackValue(
      const OrderPayload(customerUuid: 'x', notes: null, items: []),
    );
  });

  late AppDatabase db;
  late _MockOrdersApi api;
  late OrdersRepository repository;
  late SyncQueueDao queue;
  late SyncProcessor processor;
  var ids = 0;

  setUp(() {
    db = createTestDatabase();
    api = _MockOrdersApi();
    queue = SyncQueueDao(db);
    ids = 0;
    repository = OrdersRepository(
      OrdersDao(db),
      api,
      queue,
      clock: () => now,
      newId: () => 'local-${++ids}',
    );
    processor = SyncProcessor(
      orders: OrdersDao(db),
      queue: queue,
      api: api,
      clock: () => now,
      backoff: Backoff(random: FixedRandom()),
    );
  });

  tearDown(() => db.close());

  Future<OrderRow> row(String id) =>
      (db.select(db.orders)..where((o) => o.id.equals(id))).getSingle();
  Future<List<SyncQueueRow>> entries() => db.select(db.syncQueue).get();

  test('R6: create grava server_uuid, versão e itens do servidor', () async {
    final id = await repository.createDraft(testSeller, draft());
    when(() => api.create(any()))
        .thenAnswer((_) async => server(total: '40.00'));

    await processor.run(testSeller.uuid);

    final saved = await row(id);
    expect(saved.serverUuid, 'srv-1');
    expect(saved.serverVersion, 1);
    expect(saved.syncStatus, 'synced');
    expect(saved.totalCents, 4000, reason: 'o total do servidor prevalece');
    expect(saved.itemsLoaded, isTrue);
    expect(await db.select(db.orderItems).get(), hasLength(1));
    expect(await entries(), isEmpty);
    final payload =
        verify(() => api.create(captureAny())).captured.single as OrderPayload;
    expect(payload.items.single.quantity, 2);
  });

  test('R6: entradas do mesmo pedido saem em ordem', () async {
    final id = await repository.createDraft(testSeller, draft());
    // Create já tentado: a edição seguinte vira uma entrada `update`.
    await queue.markAttempt((await entries()).single.id);
    await repository.updateDraft(testSeller, id, draft(quantity: 5));
    await repository.changeStatus(testSeller, id, OrderStatus.sent);

    when(() => api.create(any())).thenAnswer((_) async => server());
    when(() => api.update('srv-1', any(), version: 1))
        .thenAnswer((_) async => server(version: 2));
    when(() => api.changeStatus('srv-1', 'sent', version: 2))
        .thenAnswer((_) async => server(version: 3, status: 'sent'));

    await processor.run(testSeller.uuid);

    verifyInOrder([
      () => api.create(any()),
      () => api.update('srv-1', any(), version: 1),
      () => api.changeStatus('srv-1', 'sent', version: 2),
    ]);
    final saved = await row(id);
    expect(saved.serverVersion, 3);
    expect(saved.status, 'sent');
    expect(saved.syncStatus, 'synced');
    expect(await entries(), isEmpty);
  });

  test('R6: create seguido de status usa a versão atualizada', () async {
    final id = await repository.createDraft(testSeller, draft());
    await repository.changeStatus(testSeller, id, OrderStatus.sent);
    when(() => api.create(any())).thenAnswer((_) async => server(version: 4));
    when(() => api.changeStatus('srv-1', 'sent', version: 4))
        .thenAnswer((_) async => server(version: 5, status: 'sent'));

    await processor.run(testSeller.uuid);

    verify(() => api.changeStatus('srv-1', 'sent', version: 4)).called(1);
    expect((await row(id)).serverVersion, 5);
  });

  test('R6: pendência seguinte mantém o conteúdo local na tela', () async {
    final id = await repository.createDraft(testSeller, draft(quantity: 7));
    await repository.changeStatus(testSeller, id, OrderStatus.sent);
    final gate = Completer<ServerOrder>();
    when(() => api.create(any())).thenAnswer((_) async => server());
    when(() => api.changeStatus(any(), any(), version: any(named: 'version')))
        .thenAnswer((_) => gate.future);

    final run = processor.run(testSeller.uuid);
    OrderRow? midway;
    await waitUntilAsync(() async {
      midway = await row(id);
      return midway!.serverUuid != null;
    });

    expect(midway!.serverUuid, 'srv-1');
    expect(midway!.status, 'sent', reason: 'status local ainda não enviado');
    expect(midway!.syncStatus, 'pending');
    expect(midway!.totalCents, 7 * 1890);

    gate.complete(server(version: 2, status: 'sent'));
    await run;
    expect((await row(id)).syncStatus, 'synced');
  });

  test('R6: falha de rede mantém a entrada e agenda nova tentativa', () async {
    final id = await repository.createDraft(testSeller, draft());
    when(() => api.create(any())).thenThrow(const NetworkFailure());

    await processor.run(testSeller.uuid);
    await processor.run(testSeller.uuid);

    final entry = (await entries()).single;
    expect(entry.attempts, 1);
    expect(entry.nextAttemptAt, now.add(const Duration(seconds: 4)));
    expect(entry.lastError, isNotNull);
    expect((await row(id)).syncStatus, 'pending');
    verify(() => api.create(any())).called(1);
    expect(
      await processor.nextWakeUp(testSeller.uuid),
      now.add(const Duration(seconds: 4)),
    );
  });

  test('R6: falha de rede repetida reagenda em no máximo 30 s', () async {
    await repository.createDraft(testSeller, draft());
    when(() => api.create(any())).thenThrow(const NetworkFailure());
    final id = (await entries()).single.id;
    await (db.update(db.syncQueue)..where((q) => q.id.equals(id))).write(
      const SyncQueueCompanion(attempts: Value(9)),
    );

    await processor.run(testSeller.uuid);

    final entry = (await entries()).single;
    expect(entry.attempts, 10);
    expect(entry.nextAttemptAt, now.add(const Duration(seconds: 30)));
  });

  test('R6: 5xx num pedido não impede o envio dos outros', () async {
    await repository.createDraft(testSeller, draft(customer: 'a'));
    final other = await repository.createDraft(
      testSeller,
      draft(customer: 'b'),
    );
    when(() => api.create(any())).thenAnswer((invocation) async {
      final payload = invocation.positionalArguments.single as OrderPayload;
      if (payload.customerUuid == 'a') throw const ServerFailure(503);
      return server(uuid: 'srv-b');
    });

    await processor.run(testSeller.uuid);

    expect((await row(other)).syncStatus, 'synced');
    expect(await entries(), hasLength(1));
  });

  test('R2: 401 preserva fila e pedidos e encerra a rodada', () async {
    final first = await repository.createDraft(
      testSeller,
      draft(customer: 'a'),
    );
    await repository.createDraft(testSeller, draft(customer: 'b'));
    when(() => api.create(any())).thenThrow(const UnauthorizedFailure());

    await processor.run(testSeller.uuid);

    verify(() => api.create(any())).called(1);
    final queued = await entries();
    expect(queued, hasLength(2));
    expect(queued.map((e) => e.attempts), [0, 0]);
    expect(queued.map((e) => e.nextAttemptAt), [null, null]);
    final saved = await row(first);
    expect(saved.syncStatus, 'pending');
    expect(saved.syncError, isNull);
  });

  test('R6: 422 grava sync_error sem travar outros pedidos', () async {
    final refused = await repository.createDraft(
      testSeller,
      draft(customer: 'a'),
    );
    final accepted = await repository.createDraft(
      testSeller,
      draft(customer: 'b'),
    );
    when(() => api.create(any())).thenAnswer((invocation) async {
      final payload = invocation.positionalArguments.single as OrderPayload;
      if (payload.customerUuid == 'a') {
        throw const ValidationFailure('Validação falhou', {
          'items.0.product_uuid': ['Produto inativo'],
        });
      }
      return server(uuid: 'srv-b');
    });

    await processor.run(testSeller.uuid);
    await processor.run(testSeller.uuid);

    final held = await row(refused);
    final error = SyncError.decode(held.syncError)!;
    expect(error.kind, SyncErrorKind.validation);
    expect(error.operation, SyncOperation.create);
    expect(error.fieldErrors['items.0.product_uuid'], ['Produto inativo']);
    expect(error.canFix, isTrue);
    expect(held.syncStatus, 'pending');
    expect((await row(accepted)).syncStatus, 'synced');
    expect((await entries()).single.orderId, refused);
    // O pedido retido não é reenviado até o vendedor agir.
    verify(() => api.create(any())).called(2);
  });

  test('R6: 404 marca pedido excluído no servidor', () async {
    await insertTestOrder(db, serverUuid: 'srv-9', syncStatus: 'synced');
    await (db.update(db.orders)..where((o) => o.id.equals('local-1'))).write(
      const OrdersCompanion(itemsLoaded: Value(true), serverVersion: Value(2)),
    );
    await repository.updateDraft(testSeller, 'local-1', draft());
    when(() => api.update('srv-9', any(), version: 2))
        .thenThrow(const NotFoundFailure('Pedido não encontrado.'));

    await processor.run(testSeller.uuid);

    final error = SyncError.decode((await row('local-1')).syncError)!;
    expect(error.kind, SyncErrorKind.notFound);
    expect(error.canFix, isFalse);
    expect(await entries(), hasLength(1));
  });

  Future<void> editedSyncedOrder({
    String id = 'local-1',
    String uuid = 'srv-9',
  }) async {
    await insertTestOrder(db, id: id, serverUuid: uuid, syncStatus: 'synced');
    await (db.update(db.orders)..where((o) => o.id.equals(id))).write(
      const OrdersCompanion(itemsLoaded: Value(true), serverVersion: Value(2)),
    );
    await repository.updateDraft(testSeller, id, draft());
  }

  test('R8: 409 busca o pedido, grava snapshot e marca conflito', () async {
    await editedSyncedOrder();
    when(() => api.update(any(), any(), version: any(named: 'version')))
        .thenThrow(const ConflictFailure('Versão desatualizada'));
    when(() => api.show('srv-9')).thenAnswer(
      (_) async => server(uuid: 'srv-9', version: 5, total: '99.00'),
    );

    await processor.run(testSeller.uuid);
    await processor.run(testSeller.uuid);

    final saved = await row('local-1');
    expect(saved.syncStatus, 'conflict');
    final snapshot = ServerOrder.decode(saved.serverSnapshot)!;
    expect(snapshot.version, 5);
    expect(snapshot.totalCents, 9900);
    expect(snapshot.items, hasLength(1));
    expect(saved.serverVersion, 2, reason: 'versão local só muda na escolha');
    expect(await entries(), hasLength(1));
    verify(() => api.update(any(), any(), version: any(named: 'version')))
        .called(1);
  });

  test('R8: conflito retém só aquele pedido', () async {
    await editedSyncedOrder(id: 'baixado-1');
    final other = await repository.createDraft(
      testSeller,
      draft(customer: 'b'),
    );
    when(() => api.update(any(), any(), version: any(named: 'version')))
        .thenThrow(const ConflictFailure('Versão desatualizada'));
    when(() => api.show(any())).thenAnswer((_) async => server(uuid: 'srv-9'));
    when(() => api.create(any()))
        .thenAnswer((_) async => server(uuid: 'srv-b'));

    await processor.run(testSeller.uuid);

    expect((await row('baixado-1')).syncStatus, 'conflict');
    expect((await row(other)).syncStatus, 'synced');
  });

  test('R8: 409 com GET falhando mantém conflito sem snapshot', () async {
    await editedSyncedOrder();
    when(() => api.update(any(), any(), version: any(named: 'version')))
        .thenThrow(const ConflictFailure('Versão desatualizada'));
    when(() => api.show(any())).thenThrow(const NetworkFailure());

    await processor.run(testSeller.uuid);

    final saved = await row('local-1');
    expect(saved.syncStatus, 'conflict');
    expect(saved.serverSnapshot, isNull);
    expect(await entries(), hasLength(1));
  });

  test('R6: ignora entradas de outro usuário', () async {
    const other = AppUser(
      uuid: 'user-2',
      name: 'Outro',
      email: 'o@x',
      type: UserType.seller,
    );
    await repository.createDraft(other, draft());

    await processor.run(testSeller.uuid);

    verifyNever(() => api.create(any()));
    expect(await entries(), hasLength(1));
  });

  test('R6: duas chamadas simultâneas rodam uma vez', () async {
    await repository.createDraft(testSeller, draft());
    final gate = Completer<ServerOrder>();
    when(() => api.create(any())).thenAnswer((_) => gate.future);

    final first = processor.run(testSeller.uuid);
    final second = processor.run(testSeller.uuid);
    expect(identical(first, second), isTrue);

    gate.complete(server());
    await Future.wait([first, second]);
    verify(() => api.create(any())).called(1);
  });

  test('R2: 401 limpa só o token e preserva fila e pedidos', () async {
    FlutterSecureStorage.setMockInitialValues({SecureStore.apiKeyKey: 'k-1'});
    final store = SecureStore();
    await store.writeSession(Session.fromJson(loginJson()).toJson());
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appConfigProvider.overrideWithValue(
          const AppConfig(apiBaseUrl: 'https://api.test', apiKey: 'k-1'),
        ),
        secureStoreProvider.overrideWithValue(store),
        appDatabaseProvider.overrideWithValue(db),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(container.dispose);
    container.read(sessionProvider);
    // Stack real: dio com interceptors respondendo 401 a qualquer envio.
    container.read(dioProvider).httpClientAdapter = FakeHttpAdapter(
      (_) => (401, {'status': 401, 'message': 'Unauthenticated.'}, const {}),
    );
    final id = await repository.createDraft(testSeller, draft());

    await container.read(syncProcessorProvider).run(testSeller.uuid);

    expect(await store.readSession(), isNull);
    expect(await store.readApiKey(), 'k-1');
    final state = container.read(sessionProvider);
    expect((state as Unauthenticated).reason, SessionEndReason.expired);
    final entry = (await entries()).single;
    expect(entry.attempts, 0);
    expect(jsonDecode(entry.payload), isA<Map<String, dynamic>>());
    expect((await row(id)).syncStatus, 'pending');
  });
}

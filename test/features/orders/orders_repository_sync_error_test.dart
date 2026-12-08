import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_failure.dart';
import 'package:pedidos_em_campo/features/orders/data/mappers.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_dao.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_draft.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/sync/data/sync_queue_dao.dart';
import 'package:pedidos_em_campo/features/sync/domain/sync_error.dart';
import 'package:pedidos_em_campo/features/sync/domain/sync_operation.dart';

import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_database.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

final now = DateTime.utc(2026, 12, 8, 15);

OrderDraft draft({int quantity = 2}) => OrderDraft(
  customer: const DraftCustomer(
    uuid: 'cust-1',
    name: 'Cliente',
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

void main() {
  late AppDatabase db;
  late _MockOrdersApi api;
  late SyncQueueDao queue;
  late OrdersDao dao;
  late OrdersRepository repository;

  setUp(() {
    db = createTestDatabase();
    api = _MockOrdersApi();
    queue = SyncQueueDao(db);
    dao = OrdersDao(db);
    repository = OrdersRepository(
      dao,
      api,
      queue,
      clock: () => now,
      newId: () => 'local-new',
    );
  });

  tearDown(() => db.close());

  /// Simula o processador retendo o pedido após uma recusa.
  Future<void> hold(
    String orderId,
    SyncOperation operation, {
    SyncErrorKind kind = SyncErrorKind.validation,
  }) async {
    final entry = (await queue.lastEntryFor(orderId))!;
    await queue.markAttempt(entry.id);
    await dao.setSyncError(
      orderId,
      SyncError(kind: kind, operation: operation, message: 'Recusado').encode(),
    );
  }

  Future<void> syncedWithItems() async {
    await insertTestOrder(db, serverUuid: 'srv-1', syncStatus: 'synced');
    await (db.update(db.orders)..where((o) => o.id.equals('local-1'))).write(
      const OrdersCompanion(itemsLoaded: Value(true), serverVersion: Value(2)),
    );
  }

  test('R6: corrigir pedido recusado reescreve a entrada bloqueada', () async {
    final id = await repository.createDraft(testSeller, draft());
    await repository.changeStatus(testSeller, id, OrderStatus.sent);
    await hold(id, SyncOperation.create);
    expect(await queue.nextReadyHeads(testSeller.uuid, now), isEmpty);

    // Status local já é "enviado", mas a criação recusada pode ser corrigida.
    final order = await repository.watchOrder(id).first;
    expect(OrdersRepository.editBlockedReason(order!), isNull);
    await repository.updateDraft(testSeller, id, draft(quantity: 9));

    final entries = await db.select(db.syncQueue).get();
    expect(entries.map((e) => e.operation), ['create', 'status']);
    expect((jsonDecode(entries.first.payload) as Map)['items'], [
      {'product_uuid': 'prod-1', 'quantity': 9},
    ]);
    final row = await dao.findById(id);
    expect(row!.syncError, isNull);
    expect(row.syncStatus, 'pending');
    final ready = await queue.nextReadyHeads(testSeller.uuid, now);
    expect(ready.single.id, entries.first.id);
  });

  test('R6: pedido excluído no servidor não pode ser corrigido', () async {
    await syncedWithItems();
    await repository.updateDraft(testSeller, 'local-1', draft());
    await hold('local-1', SyncOperation.update, kind: SyncErrorKind.notFound);

    await expectLater(
      repository.updateDraft(testSeller, 'local-1', draft(quantity: 3)),
      throwsA(isA<OrderWriteException>()),
    );
  });

  test('R6: descartar restaura a versão do servidor', () async {
    await syncedWithItems();
    await repository.updateDraft(testSeller, 'local-1', draft(quantity: 8));
    await hold('local-1', SyncOperation.update);
    when(() => api.show('srv-1')).thenAnswer(
      (_) async => ServerOrder.fromJson(
        orderJson(uuid: 'srv-1', version: 3, total: '18.90'),
      ),
    );

    await repository.discardLocalChanges(testSeller, 'local-1');

    final order = await repository.watchOrder('local-1').first;
    expect(order!.syncStatus.name, 'synced');
    expect(order.syncError, isNull);
    expect(order.serverVersion, 3);
    expect(order.totalCents, 1890);
    expect(order.items.single.quantity, 2);
    expect(await db.select(db.syncQueue).get(), isEmpty);
  });

  test('R6: descartar sem conexão mantém tudo como estava', () async {
    await syncedWithItems();
    await repository.updateDraft(testSeller, 'local-1', draft(quantity: 8));
    await hold('local-1', SyncOperation.update);
    when(() => api.show('srv-1')).thenThrow(const NetworkFailure());

    await expectLater(
      repository.discardLocalChanges(testSeller, 'local-1'),
      throwsA(isA<NetworkFailure>()),
    );

    expect(await db.select(db.syncQueue).get(), hasLength(1));
    expect((await dao.findById('local-1'))!.syncError, isNotNull);
  });

  test('R6: descartar pedido nunca criado apaga o pedido local', () async {
    final id = await repository.createDraft(testSeller, draft());
    await hold(id, SyncOperation.create);

    await repository.discardLocalChanges(testSeller, id);

    expect(await dao.findById(id), isNull);
    expect(await db.select(db.orderItems).get(), isEmpty);
    expect(await db.select(db.syncQueue).get(), isEmpty);
    verifyNever(() => api.show(any()));
  });

  test('R6: descartar pedido excluído no servidor apaga sem rede', () async {
    await syncedWithItems();
    await repository.updateDraft(testSeller, 'local-1', draft());
    await hold('local-1', SyncOperation.update, kind: SyncErrorKind.notFound);

    await repository.discardLocalChanges(testSeller, 'local-1');

    expect(await dao.findById('local-1'), isNull);
    verifyNever(() => api.show(any()));
  });
}

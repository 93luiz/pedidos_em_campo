import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_dao.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_draft.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/sync/data/sync_queue_dao.dart';
import 'package:pedidos_em_campo/features/sync/domain/sync_operation.dart';

import '../../helpers/fakes.dart';
import '../../helpers/test_database.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

class _FailingQueueDao extends SyncQueueDao {
  _FailingQueueDao(super.db);

  @override
  Future<int> enqueue({
    required String orderId,
    required String userUuid,
    required SyncOperation operation,
    required String payload,
    required DateTime now,
  }) => throw StateError('disco cheio');
}

const customer = DraftCustomer(
  uuid: 'cust-1',
  name: 'Mercado Bom Preço Ltda',
  document: '11.222.333/0001-81',
);

OrderDraft draft({int quantity = 2, String? notes, DraftCustomer? client}) =>
    OrderDraft(
      customer: client ?? customer,
      notes: notes,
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
  late OrdersRepository repository;
  var ids = 0;

  OrdersRepository build(SyncQueueDao queue) => OrdersRepository(
    OrdersDao(db),
    _MockOrdersApi(),
    queue,
    clock: () => DateTime.utc(2026, 12, 8, 15),
    newId: () => 'local-${++ids}',
  );

  setUp(() {
    db = createTestDatabase();
    ids = 0;
    repository = build(SyncQueueDao(db));
  });

  tearDown(() => db.close());

  Future<List<SyncQueueRow>> queue() => db.select(db.syncQueue).get();

  test('R5: criar grava pedido, itens e fila na mesma transação', () async {
    final id = await repository.createDraft(
      testSeller,
      draft(notes: ' Manhã '),
    );

    final order = await repository.watchOrder(id).first;
    expect(order!.status, OrderStatus.draft);
    expect(order.syncStatus.name, 'pending');
    expect(order.serverUuid, isNull);
    expect(order.totalCents, 3780);
    expect(order.isTotalEstimated, isTrue);
    expect(order.itemsLoaded, isTrue);
    expect(order.notes, 'Manhã');
    expect(order.items.single.productName, 'Café Torrado 500g');

    final entries = await queue();
    expect(entries, hasLength(1));
    expect(entries.single.operation, 'create');
    expect(entries.single.orderId, id);
    expect(jsonDecode(entries.single.payload), {
      'customer_uuid': 'cust-1',
      'notes': 'Manhã',
      'items': [
        {'product_uuid': 'prod-1', 'quantity': 2},
      ],
    });
  });

  test('R5: falha ao enfileirar desfaz o pedido', () async {
    repository = build(_FailingQueueDao(db));

    await expectLater(
      repository.createDraft(testSeller, draft()),
      throwsA(isA<StateError>()),
    );

    expect(await db.select(db.orders).get(), isEmpty);
    expect(await db.select(db.orderItems).get(), isEmpty);
    expect(await queue(), isEmpty);
  });

  test('R4: rascunho inválido não grava nada', () async {
    await expectLater(
      repository.createDraft(testSeller, draft(quantity: 0)),
      throwsA(isA<OrderValidationException>()),
    );
    expect(await db.select(db.orders).get(), isEmpty);
  });

  test('R4: editar create não tentado reescreve o payload', () async {
    final id = await repository.createDraft(testSeller, draft());

    await repository.updateDraft(testSeller, id, draft(quantity: 5));

    final entries = await queue();
    expect(entries, hasLength(1));
    expect(entries.single.operation, 'create');
    expect(
      OrderPayload.fromJson(
        jsonDecode(entries.single.payload) as Map<String, dynamic>,
      ).items.single.quantity,
      5,
    );
    final order = await repository.watchOrder(id).first;
    expect(order!.totalCents, 9450);
  });

  test('R4: editar update já tentado cria nova entrada', () async {
    await insertTestOrder(db, serverUuid: 'srv-1', syncStatus: 'synced');
    await (db.update(db.orders)..where((o) => o.id.equals('local-1'))).write(
      const OrdersCompanion(itemsLoaded: Value(true), serverVersion: Value(3)),
    );

    await repository.updateDraft(testSeller, 'local-1', draft(quantity: 1));
    await repository.updateDraft(testSeller, 'local-1', draft(quantity: 2));
    expect(await queue(), hasLength(1), reason: 'update não tentado coalesce');

    await (db.update(db.syncQueue))
        .write(const SyncQueueCompanion(attempts: Value(1)));
    await repository.updateDraft(testSeller, 'local-1', draft(quantity: 3));

    final entries = await queue();
    expect(entries.map((e) => e.operation), ['update', 'update']);
    expect(entries.last.id, greaterThan(entries.first.id));
    final row = await db.select(db.orders).getSingle();
    expect(row.syncStatus, 'pending');
    expect(row.serverVersion, 3);
  });

  test('R4: mudar status enfileira status e marca pending', () async {
    final id = await repository.createDraft(testSeller, draft());

    await repository.changeStatus(testSeller, id, OrderStatus.sent);

    final order = await repository.watchOrder(id).first;
    expect(order!.status, OrderStatus.sent);
    expect(order.syncStatus.name, 'pending');
    final entries = await queue();
    expect(entries.map((e) => e.operation), ['create', 'status']);
    expect(jsonDecode(entries.last.payload), {'status': 'sent'});
  });

  test('R4: vendedor não fatura pedido enviado', () async {
    final id = await repository.createDraft(testSeller, draft());
    await repository.changeStatus(testSeller, id, OrderStatus.sent);

    await expectLater(
      repository.changeStatus(testSeller, id, OrderStatus.invoiced),
      throwsA(isA<OrderWriteException>()),
    );
    expect(await queue(), hasLength(2));
  });

  test('R4: editar pedido fora de draft é recusado', () async {
    final id = await repository.createDraft(testSeller, draft());
    await repository.changeStatus(testSeller, id, OrderStatus.sent);

    await expectLater(
      repository.updateDraft(testSeller, id, draft(quantity: 9)),
      throwsA(isA<OrderWriteException>()),
    );

    final order = await repository.watchOrder(id).first;
    expect(order!.items.single.quantity, 2);
    expect(await queue(), hasLength(2));
  });

  test('R5: pedido sem itens baixados não pode ser editado', () async {
    await insertTestOrder(db, serverUuid: 'srv-1', syncStatus: 'synced');

    await expectLater(
      repository.updateDraft(testSeller, 'local-1', draft()),
      throwsA(
        isA<OrderWriteException>().having(
          (e) => e.message,
          'message',
          contains('Conecte-se uma vez'),
        ),
      ),
    );
    expect(await queue(), isEmpty);
    expect((await db.select(db.orders).getSingle()).syncStatus, 'synced');
  });
}

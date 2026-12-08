import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift_dev/api/migrations_native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';

import '../../generated_migrations/app_database/generated/schema.dart';
import '../../generated_migrations/app_database/generated/schema_v1.dart' as v1;
import '../../generated_migrations/app_database/generated/schema_v2.dart' as v2;

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late SchemaVerifier verifier;

  setUpAll(() => verifier = SchemaVerifier(GeneratedHelper()));

  // O banco guarda datas como texto ISO 8601 (build.yaml).
  const createdAt = '2026-12-08T12:00:00.000Z';

  final oldOrders = [
    const v1.OrdersData(
      id: 'local-1',
      serverUuid: 'srv-1',
      userUuid: 'user-1',
      customerUuid: 'cust-1',
      customerName: 'Mercado Bom Preço Ltda',
      customerDocument: '11.222.333/0001-81',
      sellerUuid: 'user-1',
      sellerName: 'Bia Vendedora',
      status: 'draft',
      notes: 'Entregar pela manhã',
      totalCents: 3780,
      serverVersion: 2,
      syncStatus: 'pending',
      itemsLoaded: 1,
      createdAt: createdAt,
      updatedAt: createdAt,
    ),
    const v1.OrdersData(
      id: 'local-2',
      userUuid: 'user-1',
      customerUuid: 'cust-2',
      customerName: 'Padaria Pão Dourado ME',
      customerDocument: '22.333.444/0001-55',
      status: 'draft',
      totalCents: 549,
      syncStatus: 'pending',
      itemsLoaded: 1,
      createdAt: createdAt,
      updatedAt: createdAt,
    ),
  ];

  final oldItems = [
    const v1.OrderItemsData(
      id: 1,
      orderId: 'local-1',
      position: 1,
      productUuid: 'prod-1',
      productName: 'Café Torrado 500g',
      quantity: 2,
      unitPriceCents: 1890,
      totalCents: 3780,
    ),
  ];

  final oldQueue = [
    const v1.SyncQueueData(
      id: 1,
      orderId: 'local-1',
      userUuid: 'user-1',
      operation: 'update',
      payload: '{"customer_uuid":"cust-1","notes":null,"items":[]}',
      attempts: 3,
      lastError: 'Sem conexão',
      createdAt: createdAt,
    ),
    const v1.SyncQueueData(
      id: 2,
      orderId: 'local-2',
      userUuid: 'user-1',
      operation: 'create',
      payload: '{}',
      attempts: 0,
      createdAt: createdAt,
    ),
  ];

  test('R10: v1→v2 preserva pedidos, itens e fila', () async {
    await verifier.testWithDataIntegrity(
      oldVersion: 1,
      newVersion: 2,
      createOld: v1.DatabaseAtV1.new,
      createNew: v2.DatabaseAtV2.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch
          ..insertAll(oldDb.orders, oldOrders)
          ..insertAll(oldDb.orderItems, oldItems)
          ..insertAll(oldDb.syncQueue, oldQueue);
      },
      validateItems: (newDb) async {
        final orders = await newDb.select(newDb.orders).get();
        expect(orders.map((o) => o.id), ['local-1', 'local-2']);
        final first = orders.first;
        expect(first.serverUuid, 'srv-1');
        expect(first.notes, 'Entregar pela manhã');
        expect(first.serverVersion, 2);
        expect(first.syncStatus, 'pending');
        expect(first.totalCents, 3780);
        expect(first.createdAt, createdAt);

        final items = await newDb.select(newDb.orderItems).get();
        expect(items.single.quantity, 2);

        final queue = await newDb.select(newDb.syncQueue).get();
        expect(queue.map((q) => (q.id, q.operation, q.attempts)), [
          (1, 'update', 3),
          (2, 'create', 0),
        ]);
        expect(queue.first.lastError, 'Sem conexão');
      },
    );
  });

  test('R10: colunas novas começam nulas', () async {
    await verifier.testWithDataIntegrity(
      oldVersion: 1,
      newVersion: 2,
      createOld: v1.DatabaseAtV1.new,
      createNew: v2.DatabaseAtV2.new,
      openTestedDatabase: AppDatabase.new,
      createItems: (batch, oldDb) {
        batch
          ..insertAll(oldDb.orders, oldOrders)
          ..insertAll(oldDb.syncQueue, oldQueue);
      },
      validateItems: (newDb) async {
        for (final order in await newDb.select(newDb.orders).get()) {
          expect(order.serverSnapshot, isNull);
          expect(order.syncError, isNull);
        }
        for (final entry in await newDb.select(newDb.syncQueue).get()) {
          expect(entry.nextAttemptAt, isNull);
        }
      },
    );
  });

  test('R10: schema v2 migrado é igual ao criado do zero', () async {
    final schema = await verifier.schemaAt(1);
    final db = AppDatabase(schema.newConnection());
    await verifier.migrateAndValidate(db, 2);
    await db.close();
  });
}

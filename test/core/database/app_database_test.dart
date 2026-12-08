import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';

import '../../helpers/test_database.dart';

void main() {
  late AppDatabase db;

  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  Future<void> insertItem({String orderId = 'local-1', int quantity = 2}) => db
      .into(db.orderItems)
      .insert(
        OrderItemsCompanion.insert(
          orderId: orderId,
          position: 1,
          productUuid: 'prod-1',
          productName: 'Café Torrado 500g',
          quantity: quantity,
          unitPriceCents: 1890,
          totalCents: quantity * 1890,
        ),
      );

  test('R10: banco novo cria todas as tabelas na versão atual', () async {
    expect(db.schemaVersion, 2);
    final rows = await db
        .customSelect("SELECT name FROM sqlite_master WHERE type = 'table'")
        .get();
    final tables = rows.map((row) => row.read<String>('name')).toSet();

    expect(
      tables,
      containsAll(<String>[
        'customers',
        'products',
        'orders',
        'order_items',
        'sync_queue',
      ]),
    );
  });

  test('R5: apagar pedido apaga itens em cascata', () async {
    await insertTestOrder(db);
    await insertItem();
    await insertItem();

    await (db.delete(db.orders)..where((o) => o.id.equals('local-1'))).go();

    expect(await db.select(db.orderItems).get(), isEmpty);
  });

  test(
    'R5: pedido com pendência na fila não pode ser apagado por engano',
    () async {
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

      await expectLater(
        (db.delete(db.orders)..where((o) => o.id.equals('local-1'))).go(),
        throwsA(isA<Exception>()),
      );
      expect(await db.select(db.orders).get(), hasLength(1));
    },
  );

  test('R4: quantidade fora de 1 a 9.999 é recusada pelo banco', () async {
    await insertTestOrder(db);

    await expectLater(insertItem(quantity: 0), throwsA(isA<Exception>()));
    await expectLater(insertItem(quantity: 10000), throwsA(isA<Exception>()));
  });

  test('R5: mesmo server_uuid não se repete para o mesmo usuário', () async {
    await insertTestOrder(db, serverUuid: 'srv-1');

    await expectLater(
      insertTestOrder(db, id: 'local-2', serverUuid: 'srv-1'),
      throwsA(isA<Exception>()),
    );
    await insertTestOrder(
      db,
      id: 'local-3',
      userUuid: 'user-2',
      serverUuid: 'srv-1',
    );
  });

  test('R5: datas voltam em UTC', () async {
    final createdAt = DateTime.utc(2026, 12, 8, 13, 30);
    await insertTestOrder(db, createdAt: createdAt);

    final order = await db.select(db.orders).getSingle();
    expect(order.createdAt.isUtc, isTrue);
    expect(order.createdAt, createdAt);
    expect(order.itemsLoaded, isFalse);
  });
}

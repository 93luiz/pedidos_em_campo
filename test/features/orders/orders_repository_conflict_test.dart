import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/features/orders/data/mappers.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_dao.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_draft.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/sync/data/sync_queue_dao.dart';

import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_database.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

final now = DateTime.utc(2026, 12, 8, 15);

ServerOrder serverVersion({int version = 5, String status = 'draft'}) =>
    ServerOrder.fromJson(
      orderJson(
        uuid: 'srv-1',
        version: version,
        status: status,
        total: '18.90',
        notes: 'alterado no servidor',
      ),
    );

void main() {
  late AppDatabase db;
  late _MockOrdersApi api;
  late OrdersDao dao;
  late OrdersRepository repository;

  setUp(() {
    db = createTestDatabase();
    api = _MockOrdersApi();
    dao = OrdersDao(db);
    repository = OrdersRepository(dao, api, SyncQueueDao(db), clock: () => now);
  });

  tearDown(() => db.close());

  Future<List<SyncQueueRow>> entries() => db.select(db.syncQueue).get();

  /// Pedido sincronizado (v2), editado no aparelho com 7 unidades e em
  /// conflito com [server] (o processador grava o snapshot).
  Future<void> conflict(ServerOrder? server, {bool markSent = false}) async {
    await insertTestOrder(db, serverUuid: 'srv-1', syncStatus: 'synced');
    await (db.update(db.orders)..where((o) => o.id.equals('local-1'))).write(
      const OrdersCompanion(
        itemsLoaded: Value(true),
        serverVersion: Value(2),
        sellerUuid: Value('user-1'),
      ),
    );
    await repository.updateDraft(
      testSeller,
      'local-1',
      const OrderDraft(
        customer: DraftCustomer(
          uuid: 'cust-9',
          name: 'Meu cliente',
          document: 'd',
        ),
        notes: 'minha observação',
        lines: [
          DraftLine(
            productUuid: 'prod-1',
            productName: 'Café Torrado 500g',
            unitPriceCents: 1890,
            quantity: 7,
          ),
        ],
      ),
    );
    if (markSent) {
      await repository.changeStatus(testSeller, 'local-1', OrderStatus.sent);
    }
    await dao.setConflict('local-1', server?.encode());
  }

  test('R8: conflito mostra as duas versões para comparar', () async {
    await conflict(serverVersion());

    final value = await repository.watchConflict('local-1').first;

    expect(value!.local.customerName, 'Meu cliente');
    expect(value.local.items.single.quantity, 7);
    expect(value.server!.notes, 'alterado no servidor');
    expect(value.server!.items.single.quantity, 2);
    expect(value.canKeepMine, isTrue);
  });

  test('R8: usar a do servidor substitui pedido e apaga a fila', () async {
    await conflict(serverVersion());

    await repository.resolveUseServer(testSeller, 'local-1');

    final order = await repository.watchOrder('local-1').first;
    expect(order!.syncStatus.name, 'synced');
    expect(order.serverVersion, 5);
    expect(order.notes, 'alterado no servidor');
    expect(order.customerUuid, 'cust-1');
    expect(order.items.single.quantity, 2);
    expect(order.totalCents, 1890);
    expect(await entries(), isEmpty);
    expect((await dao.findById('local-1'))!.serverSnapshot, isNull);
    verifyNever(() => api.show(any()));
  });

  test(
    'R8: manter a minha reescreve a fila com a versão do snapshot',
    () async {
      await conflict(serverVersion(version: 5));

      await repository.resolveKeepMine(testSeller, 'local-1');

      final row = await dao.findById('local-1');
      expect(row!.syncStatus, 'pending');
      expect(row.serverVersion, 5);
      expect(row.serverSnapshot, isNull);
      expect(row.notes, 'minha observação');
      final queued = await entries();
      expect(queued.map((e) => (e.operation, e.attempts)), [('update', 0)]);
      expect(jsonDecode(queued.single.payload), {
        'customer_uuid': 'cust-9',
        'notes': 'minha observação',
        'items': [
          {'product_uuid': 'prod-1', 'quantity': 7},
        ],
      });
    },
  );

  test(
    'R8: manter a minha com pedido local enviado gera update e status',
    () async {
      await conflict(serverVersion(), markSent: true);

      await repository.resolveKeepMine(testSeller, 'local-1');

      final queued = await entries();
      expect(queued.map((e) => e.operation), ['update', 'status']);
      expect(jsonDecode(queued.last.payload), {'status': 'sent'});
    },
  );

  test('R8: servidor fora de draft não permite manter a minha', () async {
    await conflict(serverVersion(status: 'sent'));

    final value = await repository.watchConflict('local-1').first;
    expect(value!.canKeepMine, isFalse);
    await expectLater(
      repository.resolveKeepMine(testSeller, 'local-1'),
      throwsA(isA<OrderWriteException>()),
    );
    expect((await dao.findById('local-1'))!.syncStatus, 'conflict');
    expect(await entries(), hasLength(1));
  });

  test('R8: sem snapshot, usar a do servidor busca a versão atual', () async {
    await conflict(null);
    when(() => api.show('srv-1')).thenAnswer((_) async => serverVersion());

    final value = await repository.watchConflict('local-1').first;
    expect(value!.server, isNull);
    expect(value.canKeepMine, isFalse);

    await repository.resolveUseServer(testSeller, 'local-1');

    expect((await dao.findById('local-1'))!.syncStatus, 'synced');
  });

  test('R8: buscar de novo grava o snapshot', () async {
    await conflict(null);
    when(() => api.show('srv-1')).thenAnswer((_) async => serverVersion());

    await repository.refetchSnapshot(testSeller, 'local-1');

    final value = await repository.watchConflict('local-1').first;
    expect(value!.server!.serverVersion, 5);
  });
}

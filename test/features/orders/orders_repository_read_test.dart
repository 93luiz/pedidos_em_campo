import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/core/network/api_failure.dart';
import 'package:pedidos_em_campo/features/orders/data/mappers.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_dao.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_repository.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';
import 'package:pedidos_em_campo/features/orders/domain/sync_status.dart';
import 'package:pedidos_em_campo/features/sync/data/sync_queue_dao.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_database.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

const user = 'user-1';

ServerOrder server({
  String uuid = 'srv-1',
  int version = 1,
  String status = 'draft',
  String createdAt = '2026-12-08T09:00:00-03:00',
  bool withItems = false,
}) => ServerOrder.fromJson(
  orderJson(
    uuid: uuid,
    version: version,
    status: status,
    createdAt: createdAt,
    withItems: withItems,
  ),
);

ApiPage<ServerOrder> page(
  List<ServerOrder> items, {
  int current = 1,
  int last = 1,
}) => ApiPage(
  items: items,
  meta: PageMeta(currentPage: current, lastPage: last),
);

void main() {
  late AppDatabase db;
  late _MockOrdersApi api;
  late OrdersRepository repository;

  setUp(() {
    db = createTestDatabase();
    api = _MockOrdersApi();
    repository = OrdersRepository(OrdersDao(db), api, SyncQueueDao(db));
  });

  tearDown(() => db.close());

  Future<OrderRow> rowFor(String serverUuid) => (db.select(
    db.orders,
  )..where((o) => o.serverUuid.equals(serverUuid))).getSingle();

  test('R5: página do servidor é gravada no banco', () async {
    when(() => api.list(1)).thenAnswer(
      (_) async => page([server(uuid: 'srv-1'), server(uuid: 'srv-2')]),
    );

    final meta = await repository.fetchPage(user, 1);

    expect(meta.hasMore, isFalse);
    final orders = await repository.watchOrders(user, 20).first;
    expect(orders, hasLength(2));
    final first = orders.first;
    expect(first.syncStatus, SyncStatus.synced);
    expect(first.totalCents, 3780);
    expect(first.itemsLoaded, isFalse);
    expect(first.id, isNot(first.serverUuid));
  });

  test('R5: refresh não sobrescreve pedido pending', () async {
    await insertTestOrder(db, serverUuid: 'srv-1', syncStatus: 'pending');
    when(() => api.list(1)).thenAnswer(
      (_) async => page([server(uuid: 'srv-1', version: 5, status: 'sent')]),
    );

    await repository.refreshFirstPage(user);

    final row = await rowFor('srv-1');
    expect(row.id, 'local-1');
    expect(row.status, 'draft');
    expect(row.syncStatus, 'pending');
    expect(row.serverVersion, isNull);
  });

  test('R3: remove synced ausentes na janela da página', () async {
    when(() => api.list(1)).thenAnswer(
      (_) async => page([
        server(uuid: 'novo', createdAt: '2026-12-08T11:00:00Z'),
        server(uuid: 'a', createdAt: '2026-12-08T10:00:00Z'),
        server(uuid: 'b', createdAt: '2026-12-08T09:00:00Z'),
        server(uuid: 'c', createdAt: '2026-12-08T08:00:00Z'),
        server(uuid: 'velho', createdAt: '2026-12-08T07:00:00Z'),
      ], last: 3),
    );
    await repository.fetchPage(user, 1);
    await insertTestOrder(
      db,
      id: 'local-pendente',
      syncStatus: 'pending',
      createdAt: DateTime.utc(2026, 12, 8, 9, 30),
    );

    // Página 2: "b" sumiu do servidor; "novo" e "velho" ficam fora da janela.
    when(() => api.list(2)).thenAnswer(
      (_) async => page(
        [
          server(uuid: 'a', createdAt: '2026-12-08T10:00:00Z'),
          server(uuid: 'c', createdAt: '2026-12-08T08:00:00Z'),
        ],
        current: 2,
        last: 3,
      ),
    );
    await repository.fetchPage(user, 2);

    final remaining = await db.select(db.orders).get();
    expect(
      remaining.map((o) => o.serverUuid ?? o.id),
      unorderedEquals(['novo', 'a', 'c', 'velho', 'local-pendente']),
    );
  });

  test('R3: servidor sem pedidos remove os sincronizados locais', () async {
    when(() => api.list(1)).thenAnswer((_) async => page([server()]));
    await repository.fetchPage(user, 1);
    await insertTestOrder(db, id: 'local-pendente');

    when(() => api.list(1)).thenAnswer((_) async => page([]));
    await repository.fetchPage(user, 1);

    final remaining = await db.select(db.orders).get();
    expect(remaining.map((o) => o.id), ['local-pendente']);
  });

  test('R5: detalhe grava itens e marca items_loaded', () async {
    when(() => api.list(1)).thenAnswer((_) async => page([server()]));
    await repository.fetchPage(user, 1);
    final id = (await rowFor('srv-1')).id;
    when(() => api.show('srv-1'))
        .thenAnswer((_) async => server(withItems: true));

    await repository.loadDetail(user, id);

    final order = await repository.watchOrder(id).first;
    expect(order!.itemsLoaded, isTrue);
    expect(order.items, hasLength(1));
    expect(order.items.single.unitPriceCents, 1890);
    expect(order.items.single.quantity, 2);
    expect(order.status, OrderStatus.draft);
  });

  test('R5: nova versão do servidor marca itens para rebaixar', () async {
    when(() => api.list(1)).thenAnswer((_) async => page([server()]));
    await repository.fetchPage(user, 1);
    final id = (await rowFor('srv-1')).id;
    when(() => api.show('srv-1'))
        .thenAnswer((_) async => server(withItems: true));
    await repository.loadDetail(user, id);

    when(() => api.list(1))
        .thenAnswer((_) async => page([server(version: 2, status: 'sent')]));
    await repository.refreshFirstPage(user);

    final order = await repository.watchOrder(id).first;
    expect(order!.itemsLoaded, isFalse);
    expect(order.items, isEmpty);
    expect(order.status, OrderStatus.sent);
    expect(order.serverVersion, 2);
  });

  test('R5: mesma versão mantém os itens baixados', () async {
    when(() => api.list(1)).thenAnswer((_) async => page([server()]));
    await repository.fetchPage(user, 1);
    final id = (await rowFor('srv-1')).id;
    when(() => api.show('srv-1'))
        .thenAnswer((_) async => server(withItems: true));
    await repository.loadDetail(user, id);

    await repository.refreshFirstPage(user);

    final order = await repository.watchOrder(id).first;
    expect(order!.itemsLoaded, isTrue);
    expect(order.items, hasLength(1));
  });

  test('R5: detalhe 404 remove pedido sincronizado', () async {
    when(() => api.list(1)).thenAnswer((_) async => page([server()]));
    await repository.fetchPage(user, 1);
    final id = (await rowFor('srv-1')).id;
    when(() => api.show('srv-1'))
        .thenThrow(const NotFoundFailure('Pedido não encontrado.'));

    await repository.loadDetail(user, id);

    expect(await repository.watchOrder(id).first, isNull);
  });

  test('R5: detalhe 404 com pendência mantém o pedido', () async {
    await insertTestOrder(db, serverUuid: 'srv-1');
    when(() => api.show('srv-1'))
        .thenThrow(const NotFoundFailure('Pedido não encontrado.'));

    await expectLater(
      repository.loadDetail(user, 'local-1'),
      throwsA(isA<NotFoundFailure>()),
    );
    expect(await repository.watchOrder('local-1').first, isNotNull);
  });

  test('R5: detalhe não sobrescreve itens de pedido pendente', () async {
    await insertTestOrder(db, serverUuid: 'srv-1');
    await (db.update(db.orders)..where((o) => o.id.equals('local-1'))).write(
      const OrdersCompanion(notes: Value('minha alteração')),
    );
    when(() => api.show('srv-1'))
        .thenAnswer((_) async => server(withItems: true, version: 9));

    await repository.loadDetail(user, 'local-1');

    final order = await repository.watchOrder('local-1').first;
    expect(order!.notes, 'minha alteração');
    expect(order.items, isEmpty);
  });
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/connectivity/connectivity_service.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_envelope.dart';
import 'package:pedidos_em_campo/core/network/api_failure.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';
import 'package:pedidos_em_campo/features/orders/data/mappers.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/presentation/orders_list_notifier.dart';

import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_database.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

ApiPage<ServerOrder> page(int count, {int current = 1, int last = 1}) =>
    ApiPage(
      items: [
        for (var i = 0; i < count; i++)
          ServerOrder.fromJson(
            orderJson(
              uuid: 'srv-$current-$i',
              withItems: false,
              createdAt: DateTime.utc(
                2026,
                12,
                8 - current,
                23 - i,
              ).toIso8601String(),
            ),
          ),
      ],
      meta: PageMeta(currentPage: current, lastPage: last),
    );

void main() {
  late AppDatabase db;
  late _MockOrdersApi api;
  late FakeConnectivityService connectivity;
  late ProviderContainer container;

  setUp(() {
    db = createTestDatabase();
    api = _MockOrdersApi();
    connectivity = FakeConnectivityService();
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        ordersApiProvider.overrideWithValue(api),
        connectivityServiceProvider.overrideWithValue(connectivity),
        currentUserProvider.overrideWithValue(testSeller),
      ],
    );
    container.listen(ordersListProvider, (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  OrdersListState read() => container.read(ordersListProvider);
  OrdersListNotifier notifier() => container.read(ordersListProvider.notifier);

  Future<void> seed(int count) async {
    for (var i = 0; i < count; i++) {
      await insertTestOrder(
        db,
        id: 'local-$i',
        syncStatus: 'synced',
        createdAt: DateTime.utc(2026, 12, 8, 0, i),
      );
    }
  }

  Future<void> loaded() => waitUntil(() => !read().isLoading);

  test('R3: loadMore usa o banco antes da API', () async {
    await seed(25);
    await loaded();
    await waitUntil(
      () => read().orders.length == 20 && read().orders.first.id == 'local-24',
    );

    await notifier().loadMore();
    await waitUntil(() => read().orders.length == 25);

    verifyNever(() => api.list(any()));
  });

  test('R3: para em last_page sem erro', () async {
    when(() => api.list(1)).thenAnswer((_) async => page(15, last: 2));
    when(() => api.list(2))
        .thenAnswer((_) async => page(3, current: 2, last: 2));
    await loaded();

    await notifier().loadMore();
    await waitUntil(() => read().orders.length == 15);
    expect(read().hasMore, isTrue);

    await notifier().loadMore();
    await waitUntil(() => read().orders.length == 18);
    expect(read().hasMore, isFalse);
    expect(read().pageError, isNull);

    await notifier().loadMore();
    verify(() => api.list(1)).called(1);
    verify(() => api.list(2)).called(1);
  });

  test('R3: erro de página mantém os itens e permite tentar de novo', () async {
    await seed(5);
    await loaded();
    when(() => api.list(1)).thenThrow(const ServerFailure(500));

    await notifier().loadMore();

    expect(read().pageError, isA<ServerFailure>());
    expect(read().orders, hasLength(5));
    expect(read().isLoadingMore, isFalse);

    when(() => api.list(1)).thenAnswer((_) async => page(2));
    await notifier().retry();

    expect(read().pageError, isNull);
    await waitUntil(() => read().orders.length == 7);
  });

  test('R3: lista vazia', () async {
    connectivity.online = false;
    await loaded();

    await notifier().loadMore();

    expect(read().isEmpty, isTrue);
    expect(read().loadError, isFalse);
  });

  test('R5: offline mostra pedidos salvos sem erro', () async {
    connectivity.online = false;
    await seed(3);
    await loaded();
    await waitUntil(() => read().orders.length == 3);

    await notifier().loadMore();

    expect(read().isOffline, isTrue);
    expect(read().pageError, isNull);
    expect(read().orders, hasLength(3));
    verifyNever(() => api.list(any()));
  });

  test('R11: puxar para atualizar devolve a falha e mantém a lista', () async {
    await seed(2);
    await loaded();
    when(() => api.list(1)).thenThrow(const NetworkFailure());

    final failure = await notifier().refresh();

    expect(failure, isA<NetworkFailure>());
    expect(read().orders, hasLength(2));
  });
}

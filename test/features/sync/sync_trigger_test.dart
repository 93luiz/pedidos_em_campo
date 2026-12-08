import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/connectivity/connectivity_service.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_dao.dart';
import 'package:pedidos_em_campo/features/sync/data/sync_queue_dao.dart';
import 'package:pedidos_em_campo/features/sync/domain/sync_processor.dart';
import 'package:pedidos_em_campo/features/sync/presentation/sync_trigger.dart';

import '../../helpers/fakes.dart';
import '../../helpers/test_database.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

/// Processador que só conta as rodadas e pede outra logo em seguida.
class _CountingProcessor extends SyncProcessor {
  _CountingProcessor(AppDatabase db)
    : super(
        orders: OrdersDao(db),
        queue: SyncQueueDao(db),
        api: _MockOrdersApi(),
        clock: DateTime.now,
      );

  int runs = 0;

  @override
  Future<void> run(String userUuid) async => runs++;

  @override
  Future<DateTime?> nextWakeUp(String userUuid) async => runs < 3
      ? DateTime.now().toUtc().add(const Duration(milliseconds: 10))
      : null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R6: com o sistema dizendo "sem rede", a fila é tentada e reagendada',
    () async {
      final db = createTestDatabase();
      final processor = _CountingProcessor(db);
      final container = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          currentUserProvider.overrideWithValue(testSeller),
          // Aviso de conectividade errado, como no Simulador iOS.
          connectivityServiceProvider.overrideWithValue(
            FakeConnectivityService(online: false),
          ),
          syncProcessorProvider.overrideWithValue(processor),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await db.close();
      });

      // Abrir o app dispara a primeira rodada; o Timer dispara as seguintes.
      container.read(syncTriggerProvider);

      await waitUntil(() => processor.runs >= 3);
    },
  );
}

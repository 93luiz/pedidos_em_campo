import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';

part 'sync_queue_dao.g.dart';

/// Acesso à fila de sincronização (contracts/sync-queue.md).
@DriftAccessor(tables: [SyncQueue])
class SyncQueueDao extends DatabaseAccessor<AppDatabase>
    with _$SyncQueueDaoMixin {
  SyncQueueDao(super.attachedDatabase);

  /// Quantos pedidos do usuário têm alterações ainda não enviadas.
  Stream<int> watchPendingCountForUser(String userUuid) =>
      _pendingOrdersQuery(userUuid).watchSingle();

  Future<int> countPendingForUser(String userUuid) =>
      _pendingOrdersQuery(userUuid).getSingle();

  Selectable<int> _pendingOrdersQuery(String userUuid) {
    final count = syncQueue.orderId.count(distinct: true);
    return (selectOnly(syncQueue)
          ..addColumns([count])
          ..where(syncQueue.userUuid.equals(userUuid)))
        .map((row) => row.read(count) ?? 0);
  }
}

final syncQueueDaoProvider = Provider<SyncQueueDao>(
  (ref) => SyncQueueDao(ref.watch(appDatabaseProvider)),
);

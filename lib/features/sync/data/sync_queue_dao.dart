import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/sync_operation.dart';

part 'sync_queue_dao.g.dart';

/// Acesso à fila de sincronização (contracts/sync-queue.md).
@DriftAccessor(tables: [SyncQueue])
class SyncQueueDao extends DatabaseAccessor<AppDatabase>
    with _$SyncQueueDaoMixin {
  SyncQueueDao(super.attachedDatabase);

  Future<int> enqueue({
    required String orderId,
    required String userUuid,
    required SyncOperation operation,
    required String payload,
    required DateTime now,
  }) => into(syncQueue).insert(
    SyncQueueCompanion.insert(
      orderId: orderId,
      userUuid: userUuid,
      operation: operation.name,
      payload: payload,
      createdAt: now,
    ),
  );

  /// Última entrada do pedido (maior `id`), ou `null` se não há pendência.
  Future<SyncQueueRow?> lastEntryFor(String orderId) =>
      (select(syncQueue)
            ..where((q) => q.orderId.equals(orderId))
            ..orderBy([(q) => OrderingTerm.desc(q.id)])
            ..limit(1))
          .getSingleOrNull();

  Future<void> replacePayload(int id, String payload) =>
      (update(syncQueue)..where((q) => q.id.equals(id))).write(
        SyncQueueCompanion(payload: Value(payload)),
      );

  /// Registra uma edição de cliente, itens ou observação, com coalescência
  /// (contracts/sync-queue.md, regra 2 do produtor).
  ///
  /// Se a última entrada é `create` ou `update` ainda não tentada
  /// (`attempts = 0`), ou [replaceAttempted] (pedido retido por recusa), o
  /// payload dela é reescrito: editar um `create` pendente o incorpora à
  /// criação. Senão, entra um `update` novo no fim da fila do pedido.
  Future<void> enqueueOrderEdit({
    required String orderId,
    required String userUuid,
    required String payload,
    required DateTime now,
    bool replaceAttempted = false,
  }) async {
    final last = await lastEntryFor(orderId);
    if (last != null &&
        SyncOperation.fromDb(last.operation).isCoalescible &&
        (last.attempts == 0 || replaceAttempted)) {
      await replacePayload(last.id, payload);
      return;
    }
    await enqueue(
      orderId: orderId,
      userUuid: userUuid,
      operation: SyncOperation.update,
      payload: payload,
      now: now,
    );
  }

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

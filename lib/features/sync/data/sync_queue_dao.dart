import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/sync_operation.dart';

part 'sync_queue_dao.g.dart';

/// Acesso à fila de sincronização (contracts/sync-queue.md).
@DriftAccessor(tables: [SyncQueue, Orders])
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

  Future<SyncQueueRow?> _firstEntryFor(String orderId) =>
      (select(syncQueue)
            ..where((q) => q.orderId.equals(orderId))
            ..orderBy([(q) => OrderingTerm.asc(q.id)])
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
  /// (`attempts = 0`), o payload dela é reescrito: editar um `create`
  /// pendente o incorpora à criação. Com [replaceAttempted] (pedido retido
  /// por recusa), a entrada reescrita é a retida, que é a primeira do pedido.
  /// Senão, entra um `update` novo no fim da fila do pedido.
  Future<void> enqueueOrderEdit({
    required String orderId,
    required String userUuid,
    required String payload,
    required DateTime now,
    bool replaceAttempted = false,
  }) async {
    final target = replaceAttempted
        ? await _firstEntryFor(orderId)
        : await lastEntryFor(orderId);
    if (target != null &&
        SyncOperation.fromDb(target.operation).isCoalescible &&
        (target.attempts == 0 || replaceAttempted)) {
      await replacePayload(target.id, payload);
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

  /// Próxima entrada de cada pedido do usuário que pode ser enviada agora
  /// (contracts/sync-queue.md, regra 2 do consumidor), em ordem de `id`.
  ///
  /// Só a cabeça de cada pedido conta: as entradas seguintes esperam a
  /// anterior ser aceita. Pedidos em conflito ou recusados ficam retidos sem
  /// travar os demais; cabeças em backoff esperam [now] alcançar
  /// `next_attempt_at`.
  Future<List<SyncQueueRow>> nextReadyHeads(
    String userUuid,
    DateTime now,
  ) async => [
    for (final head in await _heldAwareHeads(userUuid))
      if (head.nextAttemptAt == null || !head.nextAttemptAt!.isAfter(now)) head,
  ];

  /// Quando a próxima cabeça em backoff fica pronta, ou `null`.
  Future<DateTime?> nextWakeUp(String userUuid) async {
    DateTime? earliest;
    for (final head in await _heldAwareHeads(userUuid)) {
      final at = head.nextAttemptAt;
      if (at != null && (earliest == null || at.isBefore(earliest))) {
        earliest = at;
      }
    }
    return earliest;
  }

  /// Cabeças dos pedidos que não estão retidos (conflito ou recusa).
  Future<List<SyncQueueRow>> _heldAwareHeads(String userUuid) async {
    final query =
        select(syncQueue)
            .join([innerJoin(orders, orders.id.equalsExp(syncQueue.orderId))])
          ..where(syncQueue.userUuid.equals(userUuid))
          ..orderBy([OrderingTerm.asc(syncQueue.id)]);
    final seen = <String>{};
    final heads = <SyncQueueRow>[];
    for (final row in await query.get()) {
      final entry = row.readTable(syncQueue);
      if (!seen.add(entry.orderId)) continue;
      final order = row.readTable(orders);
      if (order.syncStatus == 'conflict' || order.syncError != null) continue;
      heads.add(entry);
    }
    return heads;
  }

  /// Marca a entrada como tentada antes do envio: a partir daqui uma edição
  /// local não reescreve mais este payload (coalescência).
  Future<void> markAttempt(int id) => customUpdate(
    'UPDATE sync_queue SET attempts = attempts + 1 WHERE id = ?',
    variables: [Variable.withInt(id)],
    updates: {syncQueue},
  );

  /// Desfaz a contagem de uma tentativa que não chegou a valer (401).
  Future<void> restoreAttempts(int id, int attempts) =>
      (update(syncQueue)..where((q) => q.id.equals(id))).write(
        SyncQueueCompanion(attempts: Value(attempts)),
      );

  Future<void> scheduleRetry(
    int id, {
    required DateTime nextAttemptAt,
    required String lastError,
  }) => (update(syncQueue)..where((q) => q.id.equals(id))).write(
    SyncQueueCompanion(
      nextAttemptAt: Value(nextAttemptAt),
      lastError: Value(lastError),
    ),
  );

  Future<void> recordError(int id, String lastError) =>
      (update(syncQueue)..where((q) => q.id.equals(id))).write(
        SyncQueueCompanion(lastError: Value(lastError)),
      );

  /// "Tentar agora" e volta da conexão: libera as entradas em backoff.
  Future<void> resetBackoff(String userUuid) =>
      (update(syncQueue)..where((q) => q.userUuid.equals(userUuid))).write(
        const SyncQueueCompanion(nextAttemptAt: Value(null)),
      );

  Future<void> deleteEntry(int id) =>
      (delete(syncQueue)..where((q) => q.id.equals(id))).go();

  Future<void> deleteForOrder(String orderId) =>
      (delete(syncQueue)..where((q) => q.orderId.equals(orderId))).go();

  Future<bool> hasEntriesFor(String orderId) async =>
      await lastEntryFor(orderId) != null;

  /// Maior `id` do usuário: muda quando entra uma pendência nova.
  Stream<int?> watchNewestEntryId(String userUuid) {
    final newest = syncQueue.id.max();
    return (selectOnly(syncQueue)
          ..addColumns([newest])
          ..where(syncQueue.userUuid.equals(userUuid)))
        .map((row) => row.read(newest))
        .watchSingle();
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

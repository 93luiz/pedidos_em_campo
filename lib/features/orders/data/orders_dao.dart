import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/database/app_database.dart';
import '../domain/sync_status.dart';
import 'mappers.dart';

part 'orders_dao.g.dart';

/// Consultas e escritas de pedidos no banco local.
@DriftAccessor(tables: [Orders, OrderItems])
class OrdersDao extends DatabaseAccessor<AppDatabase> with _$OrdersDaoMixin {
  OrdersDao(super.attachedDatabase, {String Function()? newId})
    : _newId = newId ?? const Uuid().v4;

  final String Function() _newId;

  static final _synced = SyncStatus.synced.name;

  /// Pedidos do usuário, mais novos primeiro, até [limit].
  Stream<List<OrderRow>> watchOrders(String userUuid, int limit) =>
      (select(orders)
            ..where((o) => o.userUuid.equals(userUuid))
            ..orderBy([
              (o) => OrderingTerm.desc(o.createdAt),
              (o) => OrderingTerm.desc(o.id),
            ])
            ..limit(limit))
          .watch();

  Future<int> countOrders(String userUuid) {
    final count = orders.id.count();
    return (selectOnly(orders)
          ..addColumns([count])
          ..where(orders.userUuid.equals(userUuid)))
        .map((row) => row.read(count) ?? 0)
        .getSingle();
  }

  Future<OrderRow?> findById(String id) =>
      (select(orders)..where((o) => o.id.equals(id))).getSingleOrNull();

  /// Pedido e itens; emite de novo quando qualquer um dos dois muda.
  Stream<(OrderRow, List<OrderItemRow>)?> watchOrderWithItems(String id) {
    final query =
        select(orders).join([
            leftOuterJoin(orderItems, orderItems.orderId.equalsExp(orders.id)),
          ])
          ..where(orders.id.equals(id))
          ..orderBy([OrderingTerm.asc(orderItems.position)]);
    return query.watch().map((rows) {
      if (rows.isEmpty) return null;
      return (
        rows.first.readTable(orders),
        [for (final row in rows) ?row.readTableOrNull(orderItems)],
      );
    });
  }

  /// Grava uma página da listagem do servidor (research.md §6).
  ///
  /// - Pedidos `pending`/`conflict` nunca são sobrescritos (FR-011).
  /// - Versão nova do servidor descarta os itens locais para rebaixar.
  /// - Pedidos `synced` ausentes da página, dentro da janela de `created_at`
  ///   que ela cobre, foram excluídos no servidor e são removidos.
  Future<void> upsertServerPage(
    String userUuid,
    List<ServerOrder> page, {
    required bool isFirstPage,
    required bool isLastPage,
  }) => transaction(() async {
    final uuids = [for (final order in page) order.uuid];
    final existing = {
      for (final row
          in await (select(orders)..where(
                (o) => o.userUuid.equals(userUuid) & o.serverUuid.isIn(uuids),
              ))
              .get())
        row.serverUuid!: row,
    };

    for (final server in page) {
      final row = existing[server.uuid];
      if (row == null) {
        await into(orders).insert(
          server.toCompanion(
            id: _newId(),
            userUuid: userUuid,
            itemsLoaded: false,
          ),
        );
        continue;
      }
      if (row.syncStatus != _synced) continue;

      final versionChanged = row.serverVersion != server.version;
      if (versionChanged) await _deleteItems(row.id);
      await (update(orders)..where((o) => o.id.equals(row.id))).write(
        server.toCompanion(
          id: row.id,
          userUuid: userUuid,
          itemsLoaded: row.itemsLoaded && !versionChanged,
        ),
      );
    }

    await _sweepMissing(userUuid, page, isFirstPage, isLastPage);
  });

  Future<void> _sweepMissing(
    String userUuid,
    List<ServerOrder> page,
    bool isFirstPage,
    bool isLastPage,
  ) async {
    // Página vazia no meio da listagem não define janela nenhuma.
    if (page.isEmpty && !(isFirstPage && isLastPage)) return;

    final uuids = [for (final order in page) order.uuid];
    final dates = [for (final order in page) order.createdAt]..sort();
    final delete = this.delete(orders)
      ..where(
        (o) =>
            o.userUuid.equals(userUuid) &
            o.syncStatus.equals(_synced) &
            o.serverUuid.isNotNull(),
      );
    if (uuids.isNotEmpty) delete.where((o) => o.serverUuid.isNotIn(uuids));
    // Limites estritos: empates de data na borda pertencem à página vizinha.
    if (!isFirstPage) {
      delete.where((o) => o.createdAt.isSmallerThanValue(dates.last));
    }
    if (!isLastPage) {
      delete.where((o) => o.createdAt.isBiggerThanValue(dates.first));
    }
    await delete.go();
  }

  /// Grava o pedido completo do detalhe. Devolve `false` sem tocar em nada se
  /// o pedido local tem alteração pendente ou em conflito.
  Future<bool> saveServerOrderWithItems(String userUuid, ServerOrder server) =>
      transaction(() async {
        final row =
            await (select(orders)..where(
                  (o) =>
                      o.userUuid.equals(userUuid) &
                      o.serverUuid.equals(server.uuid),
                ))
                .getSingleOrNull();
        if (row != null && row.syncStatus != _synced) return false;

        final id = row?.id ?? _newId();
        await into(orders).insertOnConflictUpdate(
          server.toCompanion(id: id, userUuid: userUuid, itemsLoaded: true),
        );
        await _deleteItems(id);
        await batch(
          (batch) => batch.insertAll(orderItems, [
            for (final item in server.items ?? const <ServerOrderItem>[])
              item.toCompanion(id),
          ]),
        );
        return true;
      });

  Future<void> insertOrder(OrdersCompanion order) => into(orders).insert(order);

  Future<void> writeOrder(String id, OrdersCompanion changes) =>
      (update(orders)..where((o) => o.id.equals(id))).write(changes);

  /// Troca todos os itens do pedido.
  Future<void> replaceItems(
    String orderId,
    List<OrderItemsCompanion> items,
  ) async {
    await _deleteItems(orderId);
    await batch((batch) => batch.insertAll(orderItems, items));
  }

  /// Grava a resposta aceita de um envio da fila.
  ///
  /// Com [stillPending] (há mais entradas do pedido na fila), só a
  /// identidade e a versão do servidor são gravadas: o conteúdo local mais
  /// novo continua na tela até a última entrada ser aceita. Sem pendências,
  /// os dados do servidor prevalecem (FR-017) e o pedido fica `synced`.
  Future<void> applyServerResult(
    String orderId,
    ServerOrder server, {
    required bool stillPending,
  }) async {
    if (stillPending) {
      await writeOrder(
        orderId,
        OrdersCompanion(
          serverUuid: Value(server.uuid),
          serverVersion: Value(server.version),
          sellerUuid: Value(server.sellerUuid),
          sellerName: Value(server.sellerName),
          syncError: const Value(null),
        ),
      );
      return;
    }
    final row = await findById(orderId);
    if (row == null) return;
    final items = server.items;
    await (update(orders)..where((o) => o.id.equals(orderId))).write(
      server
          .toCompanion(
            id: orderId,
            userUuid: row.userUuid,
            itemsLoaded: items != null,
          )
          .copyWith(
            syncError: const Value(null),
            serverSnapshot: const Value(null),
          ),
    );
    if (items != null) {
      await replaceItems(orderId, [
        for (final item in items) item.toCompanion(orderId),
      ]);
    }
  }

  /// Retém o pedido com o motivo da recusa (data-model.md `orders.sync_error`).
  Future<void> setSyncError(String orderId, String syncErrorJson) =>
      writeOrder(orderId, OrdersCompanion(syncError: Value(syncErrorJson)));

  /// Marca o pedido em conflito; [snapshotJson] é a versão do servidor
  /// (data-model.md `orders.server_snapshot`), ou `null` se não foi possível
  /// buscá-la.
  Future<void> setConflict(String orderId, String? snapshotJson) => writeOrder(
    orderId,
    OrdersCompanion(
      syncStatus: Value(SyncStatus.conflict.name),
      serverSnapshot: Value(snapshotJson),
    ),
  );

  Future<void> deleteOrder(String id) =>
      (delete(orders)..where((o) => o.id.equals(id))).go();

  /// Remove um pedido sincronizado (excluído no servidor); itens vão junto.
  Future<void> deleteSyncedOrder(String id) => (delete(
    orders,
  )..where((o) => o.id.equals(id) & o.syncStatus.equals(_synced))).go();

  Future<void> _deleteItems(String orderId) =>
      (delete(orderItems)..where((i) => i.orderId.equals(orderId))).go();
}

final ordersDaoProvider = Provider<OrdersDao>(
  (ref) => OrdersDao(ref.watch(appDatabaseProvider)),
);

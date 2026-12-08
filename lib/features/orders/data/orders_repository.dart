import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/database/app_database.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/clock.dart';
import '../../auth/domain/session.dart';
import '../../sync/data/sync_queue_dao.dart';
import '../../sync/domain/sync_error.dart';
import '../../sync/domain/sync_operation.dart';
import '../domain/order.dart';
import '../domain/order_conflict.dart';
import '../domain/order_draft.dart';
import '../domain/order_status.dart';
import '../domain/sync_status.dart';
import 'mappers.dart';
import 'orders_api.dart';
import 'orders_dao.dart';

/// Pedidos: a interface lê só daqui, e daqui só do banco (princípio I).
/// A API apenas alimenta o banco.
class OrdersRepository {
  OrdersRepository(
    this._dao,
    this._api,
    this._queue, {
    DateTime Function()? clock,
    String Function()? newId,
  }) : _clock = clock ?? DateTime.now,
       _newId = newId ?? const Uuid().v4;

  final OrdersDao _dao;
  final OrdersApi _api;
  final SyncQueueDao _queue;
  final DateTime Function() _clock;
  final String Function() _newId;

  Stream<List<Order>> watchOrders(String userUuid, int limit) => _dao
      .watchOrders(userUuid, limit)
      .map((rows) => rows.map(orderFromRow).toList());

  Future<int> countOrders(String userUuid) => _dao.countOrders(userUuid);

  Stream<Order?> watchOrder(String id) => _dao
      .watchOrderWithItems(id)
      .map((pair) => pair == null ? null : orderFromRow(pair.$1, pair.$2));

  /// Busca uma página do servidor e grava no banco. Lança [ApiFailure].
  Future<PageMeta> fetchPage(String userUuid, int page) async {
    final result = await _api.list(page);
    await _dao.upsertServerPage(
      userUuid,
      result.items,
      isFirstPage: page == 1,
      isLastPage: !result.meta.hasMore,
    );
    return result.meta;
  }

  Future<PageMeta> refreshFirstPage(String userUuid) => fetchPage(userUuid, 1);

  /// Baixa os itens de um pedido já existente no servidor.
  ///
  /// 404 remove o pedido se ele estava sincronizado (excluído no servidor);
  /// com alteração pendente, quem decide é a fila (US4). Lança [ApiFailure].
  Future<void> loadDetail(String userUuid, String orderId) async {
    final row = await _dao.findById(orderId);
    final serverUuid = row?.serverUuid;
    if (row == null || serverUuid == null) return;

    try {
      await _dao.saveServerOrderWithItems(
        userUuid,
        await _api.show(serverUuid),
      );
    } on NotFoundFailure {
      if (row.syncStatus == SyncStatus.synced.name) {
        await _dao.deleteSyncedOrder(orderId);
        return;
      }
      rethrow;
    }
  }

  /// Cria um rascunho local e a entrada `create` na mesma transação
  /// (princípio II). Devolve o id local. Lança [OrderValidationException].
  Future<String> createDraft(AppUser user, OrderDraft draft) async {
    final customer = _validated(draft);
    final id = _newId();
    final now = _clock().toUtc();
    return _dao.transaction(() async {
      await _dao.insertOrder(
        OrdersCompanion.insert(
          id: id,
          userUuid: user.uuid,
          customerUuid: customer.uuid,
          customerName: customer.name,
          customerDocument: customer.document,
          sellerUuid: Value(user.uuid),
          sellerName: Value(user.name),
          status: OrderStatus.draft.name,
          notes: Value(draft.normalizedNotes),
          totalCents: draft.totalCents,
          syncStatus: SyncStatus.pending.name,
          itemsLoaded: const Value(true),
          createdAt: now,
          updatedAt: now,
        ),
      );
      await _dao.replaceItems(id, _itemRows(id, draft));
      await _queue.enqueue(
        orderId: id,
        userUuid: user.uuid,
        operation: SyncOperation.create,
        payload: _payload(customer, draft).encode(),
        now: now,
      );
      return id;
    });
  }

  /// Edita cliente, itens e observação de um rascunho, com a fila na mesma
  /// transação. Lança [OrderValidationException] ou [OrderWriteException].
  Future<void> updateDraft(
    AppUser user,
    String orderId,
    OrderDraft draft,
  ) async {
    final customer = _validated(draft);
    final now = _clock().toUtc();
    return _dao.transaction(() async {
      final row = await _ownedRow(user, orderId);
      final reason = editBlockedReason(orderFromRow(row));
      if (reason != null) throw OrderWriteException(reason);

      await _dao.writeOrder(
        orderId,
        OrdersCompanion(
          customerUuid: Value(customer.uuid),
          customerName: Value(customer.name),
          customerDocument: Value(customer.document),
          notes: Value(draft.normalizedNotes),
          totalCents: Value(draft.totalCents),
          syncStatus: Value(SyncStatus.pending.name),
          syncError: const Value(null),
          updatedAt: Value(now),
        ),
      );
      await _dao.replaceItems(orderId, _itemRows(orderId, draft));
      // Correção de pedido recusado: reescreve a própria entrada retida,
      // que volta a ser enviada na próxima rodada.
      await _queue.enqueueOrderEdit(
        orderId: orderId,
        userUuid: user.uuid,
        payload: _payload(customer, draft).encode(),
        now: now,
        replaceAttempted: row.syncError != null,
      );
    });
  }

  /// Muda o status localmente e enfileira `status`, se o perfil pode
  /// (FR-014). Lança [OrderWriteException].
  Future<void> changeStatus(AppUser user, String orderId, OrderStatus target) {
    final now = _clock().toUtc();
    return _dao.transaction(() async {
      final row = await _ownedRow(user, orderId);
      if (row.syncStatus == SyncStatus.conflict.name) {
        throw const OrderWriteException(
          'Resolva o conflito deste pedido antes de mudar o status.',
        );
      }
      if (row.syncError != null) {
        throw const OrderWriteException(
          'Corrija ou descarte a alteração recusada antes de mudar o status.',
        );
      }
      final current = OrderStatus.fromApi(row.status);
      if (!allowedTransitions(current, user, row.sellerUuid).contains(target)) {
        throw OrderWriteException(
          'Seu perfil não pode mudar este pedido de '
          '"${current.label}" para "${target.label}".',
        );
      }

      await _dao.writeOrder(
        orderId,
        OrdersCompanion(
          status: Value(target.name),
          syncStatus: Value(SyncStatus.pending.name),
          updatedAt: Value(now),
        ),
      );
      await _queue.enqueue(
        orderId: orderId,
        userUuid: user.uuid,
        operation: SyncOperation.status,
        payload: StatusPayload(target.name).encode(),
        now: now,
      );
    });
  }

  /// Descarta as alterações locais retidas (recusa ou conflito).
  ///
  /// Pedido que nunca chegou ao servidor, ou que foi excluído lá, é apagado
  /// do aparelho. Os demais voltam à versão atual do servidor, o que exige
  /// conexão. Só roda por escolha explícita do vendedor (princípio II).
  /// Lança [ApiFailure] se não conseguir buscar a versão do servidor.
  Future<void> discardLocalChanges(AppUser user, String orderId) async {
    final row = await _ownedRow(user, orderId);
    final serverUuid = row.serverUuid;
    final excluded =
        SyncError.decode(row.syncError)?.kind == SyncErrorKind.notFound;

    if (serverUuid == null || excluded) {
      await _deleteLocally(orderId);
      return;
    }
    final ServerOrder server;
    try {
      server = await _api.show(serverUuid);
    } on NotFoundFailure {
      await _deleteLocally(orderId);
      return;
    }
    await _dao.transaction(() async {
      await _queue.deleteForOrder(orderId);
      await _dao.applyServerResult(orderId, server, stillPending: false);
    });
  }

  Future<void> _deleteLocally(String orderId) => _dao.transaction(() async {
    await _queue.deleteForOrder(orderId);
    await _dao.deleteOrder(orderId);
  });

  /// Versão local e do servidor de um pedido em conflito; `null` se o
  /// pedido não existe ou não está mais em conflito.
  Stream<OrderConflict?> watchConflict(String orderId) =>
      _dao.watchOrderWithItems(orderId).map((pair) {
        if (pair == null) return null;
        final (row, items) = pair;
        if (row.syncStatus != SyncStatus.conflict.name) return null;
        final snapshot = ServerOrder.decode(row.serverSnapshot);
        return OrderConflict(
          local: orderFromRow(row, items),
          server: snapshot == null
              ? null
              : orderFromServer(snapshot, localId: orderId),
        );
      });

  /// Busca de novo a versão do servidor de um pedido em conflito.
  /// Lança [ApiFailure].
  Future<void> refetchSnapshot(AppUser user, String orderId) async {
    final row = await _conflictRow(user, orderId);
    final server = await _api.show(row.serverUuid!);
    await _dao.setConflict(orderId, server.encode());
  }

  /// "Usar a do servidor": substitui o pedido pelo snapshot e apaga as
  /// pendências dele (FR-025). Sem snapshot, busca a versão atual.
  /// Lança [ApiFailure] se precisar buscar e não conseguir.
  Future<void> resolveUseServer(AppUser user, String orderId) async {
    final row = await _conflictRow(user, orderId);
    final server =
        ServerOrder.decode(row.serverSnapshot) ??
        await _api.show(row.serverUuid!);
    await _dao.transaction(() async {
      await _queue.deleteForOrder(orderId);
      await _dao.applyServerResult(orderId, server, stillPending: false);
    });
  }

  /// "Manter a minha": reescreve as pendências com o estado final local
  /// sobre a versão do snapshot (FR-025). Só quando o servidor ainda está em
  /// rascunho (FR-026). Lança [OrderWriteException].
  Future<void> resolveKeepMine(AppUser user, String orderId) async {
    final now = _clock().toUtc();
    await _dao.transaction(() async {
      final row = await _conflictRow(user, orderId);
      final server = ServerOrder.decode(row.serverSnapshot);
      if (server == null) {
        throw const OrderWriteException(
          'Busque a versão do servidor antes de escolher.',
        );
      }
      if (server.status != OrderStatus.draft) {
        throw const OrderWriteException(
          'O pedido não aceita mais alterações no servidor. Use a versão do '
          'servidor.',
        );
      }

      await _queue.deleteForOrder(orderId);
      await _dao.writeOrder(
        orderId,
        OrdersCompanion(
          serverVersion: Value(server.version),
          syncStatus: Value(SyncStatus.pending.name),
          serverSnapshot: const Value(null),
          syncError: const Value(null),
          updatedAt: Value(now),
        ),
      );

      // Conteúdo local só é reenviado se os itens estão no aparelho; senão o
      // conflito veio de uma mudança de status e só ela é reenviada.
      if (row.itemsLoaded) {
        final order = await watchOrder(orderId).first;
        await _queue.enqueue(
          orderId: orderId,
          userUuid: user.uuid,
          operation: SyncOperation.update,
          payload: OrderPayload(
            customerUuid: row.customerUuid,
            notes: row.notes,
            items: [
              for (final item in order!.items)
                (productUuid: item.productUuid, quantity: item.quantity),
            ],
          ).encode(),
          now: now,
        );
      }
      // Status local à frente do rascunho do servidor: refaz o caminho.
      final local = OrderStatus.fromApi(row.status);
      for (final target in [OrderStatus.sent, OrderStatus.invoiced]) {
        if (local.index < target.index) break;
        await _queue.enqueue(
          orderId: orderId,
          userUuid: user.uuid,
          operation: SyncOperation.status,
          payload: StatusPayload(target.name).encode(),
          now: now,
        );
      }
    });
  }

  Future<OrderRow> _conflictRow(AppUser user, String orderId) async {
    final row = await _ownedRow(user, orderId);
    if (row.syncStatus != SyncStatus.conflict.name || row.serverUuid == null) {
      throw const OrderWriteException('Este pedido não está em conflito.');
    }
    return row;
  }

  /// Motivo pelo qual o pedido não pode ser editado, ou `null` se pode.
  static String? editBlockedReason(Order order) {
    final error = order.syncError;
    if (error != null && !error.canFix) {
      return 'O servidor recusou este pedido. Só é possível descartar a '
          'alteração.';
    }
    // Pedido recusado por dado inválido pode ser corrigido mesmo que o
    // status local já seja "enviado" (create recusado antes do status).
    if (order.status != OrderStatus.draft && error == null) {
      return 'Só pedidos em rascunho podem ser editados.';
    }
    if (order.syncStatus == SyncStatus.conflict) {
      return 'Resolva o conflito deste pedido antes de editá-lo.';
    }
    if (!order.itemsLoaded) {
      return 'Os itens deste pedido ainda não foram baixados. '
          'Conecte-se uma vez para poder editá-lo.';
    }
    return null;
  }

  DraftCustomer _validated(OrderDraft draft) {
    final errors = validateDraft(draft);
    if (!errors.isEmpty) throw OrderValidationException(errors);
    return draft.customer!;
  }

  Future<OrderRow> _ownedRow(AppUser user, String orderId) async {
    final row = await _dao.findById(orderId);
    if (row == null || row.userUuid != user.uuid) {
      throw const OrderWriteException('Pedido não encontrado no aparelho.');
    }
    return row;
  }

  static List<OrderItemsCompanion> _itemRows(
    String orderId,
    OrderDraft draft,
  ) => [
    for (final (index, line) in draft.lines.indexed)
      OrderItemsCompanion.insert(
        orderId: orderId,
        position: index + 1,
        productUuid: line.productUuid,
        productName: line.productName,
        quantity: line.quantity,
        unitPriceCents: line.unitPriceCents,
        totalCents: line.totalCents,
      ),
  ];

  static OrderPayload _payload(DraftCustomer customer, OrderDraft draft) =>
      OrderPayload(
        customerUuid: customer.uuid,
        notes: draft.normalizedNotes,
        items: [
          for (final line in draft.lines)
            (productUuid: line.productUuid, quantity: line.quantity),
        ],
      );
}

final ordersRepositoryProvider = Provider<OrdersRepository>(
  (ref) => OrdersRepository(
    ref.watch(ordersDaoProvider),
    ref.watch(ordersApiProvider),
    ref.watch(syncQueueDaoProvider),
    clock: ref.watch(clockProvider),
  ),
);

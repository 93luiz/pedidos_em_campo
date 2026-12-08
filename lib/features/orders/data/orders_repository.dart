import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_failure.dart';
import '../domain/order.dart';
import '../domain/sync_status.dart';
import 'mappers.dart';
import 'orders_api.dart';
import 'orders_dao.dart';

/// Pedidos: a interface lê só daqui, e daqui só do banco (princípio I).
/// A API apenas alimenta o banco.
class OrdersRepository {
  OrdersRepository(this._dao, this._api);

  final OrdersDao _dao;
  final OrdersApi _api;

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
}

final ordersRepositoryProvider = Provider<OrdersRepository>(
  (ref) => OrdersRepository(
    ref.watch(ordersDaoProvider),
    ref.watch(ordersApiProvider),
  ),
);

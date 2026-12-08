import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/clock.dart';
import '../../orders/data/mappers.dart';
import '../../orders/data/orders_api.dart';
import '../../orders/data/orders_dao.dart';
import '../data/sync_queue_dao.dart';
import 'backoff.dart';
import 'sync_error.dart';
import 'sync_operation.dart';

/// Envia a fila ao servidor (contracts/sync-queue.md e research.md §4).
///
/// Uma rodada por vez (single-flight). Nenhuma entrada sai da fila sem 2xx
/// do servidor; recusas retêm só o pedido afetado.
class SyncProcessor {
  SyncProcessor({
    required this._orders,
    required this._queue,
    required this._api,
    required this._clock,
    Backoff? backoff,
  }) : _backoff = backoff ?? Backoff();

  final OrdersDao _orders;
  final SyncQueueDao _queue;
  final OrdersApi _api;
  final DateTime Function() _clock;
  final Backoff _backoff;

  /// Evita laço infinito se o servidor aceitar e algo recriar entradas.
  static const _maxSendsPerRun = 500;

  Future<void>? _running;

  /// Processa as pendências de [userUuid]. Chamadas durante uma rodada
  /// recebem a mesma rodada.
  Future<void> run(String userUuid) =>
      _running ??= _run(userUuid).whenComplete(() => _running = null);

  /// Quando a próxima entrada em backoff fica pronta (para o `Timer`).
  Future<DateTime?> nextWakeUp(String userUuid) => _queue.nextWakeUp(userUuid);

  Future<void> _run(String userUuid) async {
    var sends = 0;
    while (sends < _maxSendsPerRun) {
      final heads = await _queue.nextReadyHeads(userUuid, _now());
      if (heads.isEmpty) return;
      for (final head in heads) {
        sends++;
        if (await _send(head) == _Outcome.stopRun) return;
      }
    }
  }

  Future<_Outcome> _send(SyncQueueRow entry) async {
    final order = await _orders.findById(entry.orderId);
    if (order == null) return _Outcome.next;

    final operation = SyncOperation.fromDb(entry.operation);
    await _queue.markAttempt(entry.id);
    final attempts = entry.attempts + 1;

    try {
      final result = await _request(operation, entry, order);
      await _orders.transaction(() async {
        await _queue.deleteEntry(entry.id);
        await _orders.applyServerResult(
          order.id,
          result,
          stillPending: await _queue.hasEntriesFor(order.id),
        );
      });
      return _Outcome.next;
    } on UnauthorizedFailure {
      // O interceptor já apagou o token e levou ao login. A tentativa não
      // conta e nada muda na fila nem no pedido.
      await _queue.restoreAttempts(entry.id, entry.attempts);
      return _Outcome.stopRun;
    } on ConflictFailure {
      return _markConflict(order);
    } on ValidationFailure catch (failure) {
      await _hold(
        entry,
        operation,
        SyncErrorKind.validation,
        failure.message,
        failure.errors,
      );
      return _Outcome.next;
    } on ForbiddenFailure catch (failure) {
      await _hold(entry, operation, SyncErrorKind.forbidden, failure.message);
      return _Outcome.next;
    } on NotFoundFailure {
      await _hold(
        entry,
        operation,
        SyncErrorKind.notFound,
        'Este pedido foi excluído no servidor. Descarte a alteração para '
        'removê-lo do aparelho.',
      );
      return _Outcome.next;
    } on ApiFailure catch (failure) {
      await _queue.scheduleRetry(
        entry.id,
        nextAttemptAt: _now().add(_backoff.delayAfter(failure, attempts)),
        lastError: failure.message,
      );
      // Sem rede ou com limite de requisições, insistir agora não adianta.
      return failure is ServerFailure ? _Outcome.next : _Outcome.stopRun;
    }
  }

  /// O 409 não traz a versão do servidor: busca o pedido e guarda o
  /// snapshot para o vendedor comparar (research.md §5). Se a busca falhar, o
  /// conflito fica sem snapshot e a tela de conflito oferece buscar de novo.
  Future<_Outcome> _markConflict(OrderRow order) async {
    String? snapshot;
    var outcome = _Outcome.next;
    try {
      snapshot = (await _api.show(order.serverUuid!)).encode();
    } on UnauthorizedFailure {
      outcome = _Outcome.stopRun;
    } on ApiFailure {
      // Sem snapshot por enquanto; o conflito é registrado mesmo assim.
    }
    await _orders.setConflict(order.id, snapshot);
    return outcome;
  }

  Future<ServerOrder> _request(
    SyncOperation operation,
    SyncQueueRow entry,
    OrderRow order,
  ) {
    final payload = jsonDecode(entry.payload) as Map<String, dynamic>;
    final serverUuid = order.serverUuid;
    final version = order.serverVersion;

    if (operation == SyncOperation.create && serverUuid == null) {
      return _api.create(OrderPayload.fromJson(payload));
    }
    // Uma entrada posterior ao create só chega aqui depois dele aceito, que
    // grava server_uuid e versão; sem eles a entrada não pode ser enviada.
    if (serverUuid == null || version == null) {
      throw const ValidationFailure('O pedido ainda não existe no servidor.');
    }
    return switch (operation) {
      SyncOperation.status => _api.changeStatus(
        serverUuid,
        StatusPayload.fromJson(payload).status,
        version: version,
      ),
      // `create` repetido de um pedido já criado vira edição.
      _ => _api.update(
        serverUuid,
        OrderPayload.fromJson(payload),
        version: version,
      ),
    };
  }

  Future<void> _hold(
    SyncQueueRow entry,
    SyncOperation operation,
    SyncErrorKind kind,
    String message, [
    Map<String, List<String>> fieldErrors = const {},
  ]) => _orders.transaction(() async {
    await _queue.recordError(entry.id, message);
    await _orders.setSyncError(
      entry.orderId,
      SyncError(
        kind: kind,
        operation: operation,
        message: message,
        fieldErrors: fieldErrors,
      ).encode(),
    );
  });

  DateTime _now() => _clock().toUtc();
}

enum _Outcome { next, stopRun }

final syncProcessorProvider = Provider<SyncProcessor>(
  (ref) => SyncProcessor(
    orders: ref.watch(ordersDaoProvider),
    queue: ref.watch(syncQueueDaoProvider),
    api: ref.watch(ordersApiProvider),
    clock: ref.watch(clockProvider),
  ),
);

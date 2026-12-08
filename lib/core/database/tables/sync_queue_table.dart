import 'package:drift/drift.dart';

import 'order_tables.dart';

/// Fila de envio ao servidor (data-model.md `sync_queue.*`).
@DataClassName('SyncQueueRow')
class SyncQueue extends Table {
  /// Define a ordem de envio (FR-019).
  IntColumn get id => integer().autoIncrement()();

  /// Id **local** do pedido. Sem cascade: um pedido com pendências não pode
  /// sumir por acidente; quem apaga remove as entradas antes.
  TextColumn get orderId => text().references(Orders, #id)();

  /// Só é enviada com a sessão deste usuário (FR-022).
  TextColumn get userUuid => text()();

  /// `create`, `update` ou `status`.
  TextColumn get operation => text()();

  /// JSON descrito em contracts/sync-queue.md.
  TextColumn get payload => text()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();

  /// Último erro técnico, sem headers nem segredos.
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  /// v2: backoff; nulo = pode enviar já.
  DateTimeColumn get nextAttemptAt => dateTime().nullable()();
}

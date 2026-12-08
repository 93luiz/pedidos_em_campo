import 'package:drift/drift.dart';

/// Pedidos locais e baixados do servidor (data-model.md `orders.*`).
@DataClassName('OrderRow')
@TableIndex(name: 'orders_user_created_at', columns: {#userUuid, #createdAt})
class Orders extends Table {
  /// uuid v4 local e imutável; a fila referencia este id.
  TextColumn get id => text()();

  /// Nulo até a criação ser aceita pelo servidor.
  TextColumn get serverUuid => text().nullable()();

  /// Conta local dona da linha.
  TextColumn get userUuid => text()();
  TextColumn get customerUuid => text()();

  // Desnormalizados: o cliente pode sumir do catálogo.
  TextColumn get customerName => text()();
  TextColumn get customerDocument => text()();
  TextColumn get sellerUuid => text().nullable()();
  TextColumn get sellerName => text().nullable()();

  /// `draft`, `sent` ou `invoiced`.
  TextColumn get status => text()();
  TextColumn get notes => text().nullable().withLength(max: 1000)();

  /// Estimado enquanto `sync_status != synced` (FR-017).
  IntColumn get totalCents => integer()();

  /// Última versão conhecida do servidor, usada no lock otimista.
  IntColumn get serverVersion => integer().nullable()();

  /// `synced`, `pending` ou `conflict`.
  TextColumn get syncStatus => text()();

  /// Itens já baixados ou criados neste aparelho.
  BoolColumn get itemsLoaded => boolean().withDefault(const Constant(false))();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  /// v2: JSON do `OrderResource` buscado após um 409 (conflito).
  TextColumn get serverSnapshot => text().nullable()();

  /// v2: JSON com o motivo da recusa (422/403/404) exibido ao vendedor.
  TextColumn get syncError => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {userUuid, serverUuid},
  ];
}

/// Itens do pedido (data-model.md `order_items.*`).
@DataClassName('OrderItemRow')
class OrderItems extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Apagar o pedido apaga os itens.
  TextColumn get orderId =>
      text().references(Orders, #id, onDelete: KeyAction.cascade)();

  /// Ordem de exibição.
  IntColumn get position => integer()();
  TextColumn get productUuid => text()();
  TextColumn get productName => text()();

  /// 1 a 9.999.
  IntColumn get quantity => integer().customConstraint(
    'NOT NULL CHECK (quantity BETWEEN 1 AND 9999)',
  )();
  IntColumn get unitPriceCents => integer()();
  IntColumn get totalCents => integer()();
}

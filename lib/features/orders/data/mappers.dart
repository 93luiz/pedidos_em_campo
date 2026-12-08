import 'package:drift/drift.dart' show Value;

import '../../../core/database/app_database.dart';
import '../../../core/utils/money.dart';
import '../../sync/domain/sync_error.dart';
import '../domain/order.dart';
import '../domain/order_item.dart';
import '../domain/order_status.dart';
import '../domain/sync_status.dart';

/// Pedido como chega da API (`OrderSummaryResource` ou `OrderResource`).
class ServerOrder {
  const ServerOrder({
    required this.uuid,
    required this.status,
    required this.customerUuid,
    required this.customerName,
    required this.customerDocument,
    required this.sellerUuid,
    required this.sellerName,
    required this.notes,
    required this.totalCents,
    required this.version,
    required this.createdAt,
    required this.updatedAt,
    this.items,
  });

  factory ServerOrder.fromJson(Map<String, dynamic> json) {
    final customer = json['customer'] as Map<String, dynamic>;
    final seller = json['seller'] as Map<String, dynamic>?;
    final items = json['items'] as List<dynamic>?;
    return ServerOrder(
      uuid: json['uuid'] as String,
      status: OrderStatus.fromApi(json['status'] as String),
      customerUuid: customer['uuid'] as String,
      customerName: customer['name'] as String,
      customerDocument: customer['document'] as String? ?? '',
      sellerUuid: seller?['uuid'] as String?,
      sellerName: seller?['name'] as String?,
      notes: json['notes'] as String?,
      totalCents: parseCents(json['total'] as Object),
      version: (json['version'] as num).toInt(),
      createdAt: parseApiDate(json['created_at'] as String),
      updatedAt: parseApiDate(json['updated_at'] as String),
      items: items == null
          ? null
          : [
              for (final (index, item) in items.indexed)
                ServerOrderItem.fromJson(
                  item as Map<String, dynamic>,
                  fallbackPosition: index + 1,
                ),
            ],
    );
  }

  final String uuid;
  final OrderStatus status;
  final String customerUuid;
  final String customerName;
  final String customerDocument;
  final String? sellerUuid;
  final String? sellerName;
  final String? notes;
  final int totalCents;
  final int version;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Só vem no detalhe (`GET /orders/{uuid}`) e nas respostas de escrita.
  final List<ServerOrderItem>? items;

  /// Linha de `orders` já sincronizada, preservando o id local.
  OrdersCompanion toCompanion({
    required String id,
    required String userUuid,
    required bool itemsLoaded,
  }) => OrdersCompanion.insert(
    id: id,
    serverUuid: Value(uuid),
    userUuid: userUuid,
    customerUuid: customerUuid,
    customerName: customerName,
    customerDocument: customerDocument,
    sellerUuid: Value(sellerUuid),
    sellerName: Value(sellerName),
    status: status.name,
    notes: Value(notes),
    totalCents: totalCents,
    serverVersion: Value(version),
    syncStatus: SyncStatus.synced.name,
    itemsLoaded: Value(itemsLoaded),
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}

class ServerOrderItem {
  const ServerOrderItem({
    required this.position,
    required this.productUuid,
    required this.productName,
    required this.quantity,
    required this.unitPriceCents,
    required this.totalCents,
  });

  factory ServerOrderItem.fromJson(
    Map<String, dynamic> json, {
    required int fallbackPosition,
  }) => ServerOrderItem(
    position: (json['position'] as num?)?.toInt() ?? fallbackPosition,
    productUuid: json['product_uuid'] as String,
    productName: json['product_name'] as String,
    quantity: (json['quantity'] as num).toInt(),
    unitPriceCents: parseCents(json['unit_price'] as Object),
    totalCents: parseCents(json['total'] as Object),
  );

  final int position;
  final String productUuid;
  final String productName;
  final int quantity;
  final int unitPriceCents;
  final int totalCents;

  OrderItemsCompanion toCompanion(String orderId) => OrderItemsCompanion.insert(
    orderId: orderId,
    position: position,
    productUuid: productUuid,
    productName: productName,
    quantity: quantity,
    unitPriceCents: unitPriceCents,
    totalCents: totalCents,
  );
}

Order orderFromRow(OrderRow row, [List<OrderItemRow> items = const []]) =>
    Order(
      id: row.id,
      serverUuid: row.serverUuid,
      customerUuid: row.customerUuid,
      customerName: row.customerName,
      customerDocument: row.customerDocument,
      sellerUuid: row.sellerUuid,
      sellerName: row.sellerName,
      status: OrderStatus.fromApi(row.status),
      notes: row.notes,
      totalCents: row.totalCents,
      serverVersion: row.serverVersion,
      syncStatus: SyncStatus.fromDb(row.syncStatus),
      itemsLoaded: row.itemsLoaded,
      createdAt: row.createdAt,
      updatedAt: row.updatedAt,
      syncError: SyncError.decode(row.syncError),
      items: [
        for (final item in items)
          OrderItem(
            position: item.position,
            productUuid: item.productUuid,
            productName: item.productName,
            quantity: item.quantity,
            unitPriceCents: item.unitPriceCents,
            totalCents: item.totalCents,
          ),
      ],
    );

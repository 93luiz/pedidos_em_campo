import '../../sync/domain/sync_error.dart';
import 'order_item.dart';
import 'order_status.dart';
import 'sync_status.dart';

/// Pedido como a interface vê: sempre lido do banco local.
class Order {
  const Order({
    required this.id,
    required this.serverUuid,
    required this.customerUuid,
    required this.customerName,
    required this.customerDocument,
    required this.sellerUuid,
    required this.sellerName,
    required this.status,
    required this.notes,
    required this.totalCents,
    required this.serverVersion,
    required this.syncStatus,
    required this.itemsLoaded,
    required this.createdAt,
    required this.updatedAt,
    this.syncError,
    this.items = const [],
  });

  /// Id local (uuid v4); estável mesmo antes de existir no servidor.
  final String id;
  final String? serverUuid;
  final String customerUuid;
  final String customerName;
  final String customerDocument;
  final String? sellerUuid;
  final String? sellerName;
  final OrderStatus status;
  final String? notes;
  final int totalCents;
  final int? serverVersion;
  final SyncStatus syncStatus;
  final bool itemsLoaded;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Recusa do servidor que retém este pedido até o vendedor agir.
  final SyncError? syncError;
  final List<OrderItem> items;

  /// Total calculado com preços locais enquanto não sincroniza (FR-017).
  bool get isTotalEstimated => syncStatus != SyncStatus.synced;
}

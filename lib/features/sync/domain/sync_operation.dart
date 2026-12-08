import 'dart:convert';

/// Intenção registrada na fila (data-model.md `sync_queue.operation`).
enum SyncOperation {
  /// `POST /orders`
  create,

  /// `PUT /orders/{server_uuid}`
  update,

  /// `PATCH /orders/{server_uuid}/status`
  status;

  static SyncOperation fromDb(String value) =>
      SyncOperation.values.byName(value);

  /// Só criação e edição podem ter o payload reescrito (coalescência).
  bool get isCoalescible => this == create || this == update;
}

/// Payload de `create` e `update` (data-model.md `sync_queue.payload`).
///
/// A `version` nunca entra aqui: é lida de `orders.server_version` no envio.
class OrderPayload {
  const OrderPayload({
    required this.customerUuid,
    required this.notes,
    required this.items,
  });

  factory OrderPayload.fromJson(Map<String, dynamic> json) => OrderPayload(
    customerUuid: json['customer_uuid'] as String,
    notes: json['notes'] as String?,
    items: [
      for (final item in (json['items'] as List).cast<Map<String, dynamic>>())
        (
          productUuid: item['product_uuid'] as String,
          quantity: (item['quantity'] as num).toInt(),
        ),
    ],
  );

  final String customerUuid;
  final String? notes;
  final List<({String productUuid, int quantity})> items;

  Map<String, dynamic> toJson() => {
    'customer_uuid': customerUuid,
    'notes': notes,
    'items': [
      for (final item in items)
        {'product_uuid': item.productUuid, 'quantity': item.quantity},
    ],
  };

  String encode() => jsonEncode(toJson());
}

/// Payload de `status`.
class StatusPayload {
  const StatusPayload(this.status);

  factory StatusPayload.fromJson(Map<String, dynamic> json) =>
      StatusPayload(json['status'] as String);

  /// `sent` ou `invoiced`.
  final String status;

  Map<String, dynamic> toJson() => {'status': status};

  String encode() => jsonEncode(toJson());
}

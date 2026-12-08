/// Status do pedido no servidor (data-model.md `orders.status`).
enum OrderStatus {
  draft('Rascunho'),
  sent('Enviado'),
  invoiced('Faturado');

  const OrderStatus(this.label);

  /// Rótulo pt-BR exibido na interface.
  final String label;

  static OrderStatus fromApi(String value) => OrderStatus.values.firstWhere(
    (status) => status.name == value,
    orElse: () => throw FormatException('Status de pedido inválido', value),
  );
}

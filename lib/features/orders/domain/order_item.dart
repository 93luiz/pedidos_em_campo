/// Item do pedido, com nome e preço gravados na hora da criação/edição.
class OrderItem {
  const OrderItem({
    required this.position,
    required this.productUuid,
    required this.productName,
    required this.quantity,
    required this.unitPriceCents,
    required this.totalCents,
  });

  final int position;
  final String productUuid;
  final String productName;
  final int quantity;
  final int unitPriceCents;
  final int totalCents;
}

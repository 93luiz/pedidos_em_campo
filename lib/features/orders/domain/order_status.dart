import '../../auth/domain/session.dart';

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

/// Transições que o perfil logado pode fazer (FR-014).
///
/// Rascunho → enviado: vendedor dono ou admin. Enviado → faturado: só admin.
List<OrderStatus> allowedTransitions(
  OrderStatus status,
  AppUser user,
  String? sellerUuid,
) => switch (status) {
  OrderStatus.draft when user.isAdmin || sellerUuid == user.uuid => const [
    OrderStatus.sent,
  ],
  OrderStatus.sent when user.isAdmin => const [OrderStatus.invoiced],
  _ => const [],
};

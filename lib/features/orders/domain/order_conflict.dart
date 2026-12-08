import 'order.dart';
import 'order_status.dart';

/// Pedido em conflito: a versão do aparelho e a do servidor (FR-024).
class OrderConflict {
  const OrderConflict({required this.local, required this.server});

  final Order local;

  /// `null` enquanto a versão do servidor não pôde ser buscada.
  final Order? server;

  /// "Manter a minha" só quando o servidor ainda aceita alterações (FR-026).
  bool get canKeepMine => server?.status == OrderStatus.draft;
}

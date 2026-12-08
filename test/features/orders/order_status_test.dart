import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/features/auth/domain/session.dart';
import 'package:pedidos_em_campo/features/orders/domain/order_status.dart';

import '../../helpers/fakes.dart';

void main() {
  const admin = AppUser(
    uuid: 'admin-1',
    name: 'Admin',
    email: 'admin@exemplo.com',
    type: UserType.admin,
  );

  test('R4: vendedor dono só envia rascunho', () {
    expect(allowedTransitions(OrderStatus.draft, testSeller, testSeller.uuid), [
      OrderStatus.sent,
    ]);
    expect(allowedTransitions(OrderStatus.draft, testSeller, 'outro'), isEmpty);
    expect(
      allowedTransitions(OrderStatus.sent, testSeller, testSeller.uuid),
      isEmpty,
    );
  });

  test('R4: só admin fatura enviado', () {
    expect(allowedTransitions(OrderStatus.sent, admin, 'vendedor'), [
      OrderStatus.invoiced,
    ]);
    expect(allowedTransitions(OrderStatus.draft, admin, 'vendedor'), [
      OrderStatus.sent,
    ]);
  });

  test('R4: faturado não tem transições', () {
    expect(allowedTransitions(OrderStatus.invoiced, admin, 'x'), isEmpty);
    expect(
      allowedTransitions(OrderStatus.invoiced, testSeller, testSeller.uuid),
      isEmpty,
    );
  });
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_form_page.dart';

import '../../helpers/fakes.dart';
import '../../helpers/test_database.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

void main() {
  testWidgets(
    'R4: salvar sem cliente e sem itens mostra os campos a corrigir',
    (tester) async {
      final db = createTestDatabase();
      addTearDown(db.close);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appDatabaseProvider.overrideWithValue(db),
            ordersApiProvider.overrideWithValue(_MockOrdersApi()),
            currentUserProvider.overrideWithValue(testSeller),
          ],
          child: const MaterialApp(home: OrderFormPage()),
        ),
      );

      expect(find.text('Novo pedido'), findsOneWidget);
      expect(find.text('Total estimado'), findsOneWidget);

      await tester.tap(find.text('Salvar pedido'));
      await tester.pump();

      expect(find.text('Escolha um cliente.'), findsOneWidget);
      expect(find.text('Adicione ao menos um item.'), findsOneWidget);
    },
  );
}

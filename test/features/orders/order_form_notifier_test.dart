import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/features/auth/presentation/session_notifier.dart';
import 'package:pedidos_em_campo/features/customers/domain/customer.dart';
import 'package:pedidos_em_campo/features/orders/data/orders_api.dart';
import 'package:pedidos_em_campo/features/orders/presentation/order_form_notifier.dart';
import 'package:pedidos_em_campo/features/products/domain/product.dart';

import '../../helpers/fakes.dart';
import '../../helpers/fixtures.dart';
import '../../helpers/test_database.dart';

class _MockOrdersApi extends Mock implements OrdersApi {}

final cafe = Product.fromJson(productJson(uuid: 'cafe', price: '18.90'));
final acucar = Product.fromJson(productJson(uuid: 'acucar', price: '5.49'));
final cliente = Customer.fromJson(customerJson());

void main() {
  late AppDatabase db;
  late ProviderContainer container;

  setUp(() {
    db = createTestDatabase();
    container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        ordersApiProvider.overrideWithValue(_MockOrdersApi()),
        currentUserProvider.overrideWithValue(testSeller),
      ],
    );
    container.listen(orderFormProvider(null), (_, _) {});
  });

  tearDown(() async {
    container.dispose();
    await db.close();
  });

  OrderFormNotifier form() => container.read(orderFormProvider(null).notifier);
  OrderFormState read() => container.read(orderFormProvider(null));

  Future<void> expectNothingSaved() async {
    expect(await db.select(db.orders).get(), isEmpty);
    expect(await db.select(db.syncQueue).get(), isEmpty);
  }

  test('R4: sem cliente não salva', () async {
    form().addProduct(cafe);

    expect(await form().save(), isNull);

    expect(read().errors.customer, 'Escolha um cliente.');
    await expectNothingSaved();
  });

  test('R4: sem itens ou com 101 itens não salva', () async {
    form().selectCustomer(cliente);

    expect(await form().save(), isNull);
    expect(read().errors.items, 'Adicione ao menos um item.');

    for (var i = 0; i < 101; i++) {
      form().addProduct(Product.fromJson(productJson(uuid: 'p-$i')));
    }
    expect(read().lines, hasLength(101));
    expect(await form().save(), isNull);
    expect(read().errors.items, contains('no máximo 100'));
    await expectNothingSaved();
  });

  test('R4: quantidade 0 ou 10000 não salva', () async {
    form()
      ..selectCustomer(cliente)
      ..addProduct(cafe)
      ..addProduct(acucar)
      ..setQuantity(0, 0)
      ..setQuantity(1, 10000);

    expect(await form().save(), isNull);

    expect(read().errors.quantities.keys, [0, 1]);
    await expectNothingSaved();
  });

  test('R4: observação com 1001 caracteres não salva', () async {
    form()
      ..selectCustomer(cliente)
      ..addProduct(cafe)
      ..setNotes('a' * 1001);

    expect(await form().save(), isNull);

    expect(read().errors.notes, contains('1000'));
    await expectNothingSaved();

    form().setNotes('a' * 1000);
    expect(await form().save(), isNotNull);
  });

  test('R4: total estimado com preços locais', () async {
    form()
      ..selectCustomer(cliente)
      ..addProduct(cafe)
      ..addProduct(acucar)
      ..setQuantity(0, 2)
      ..setQuantity(1, 3);

    expect(read().totalCents, 2 * 1890 + 3 * 549);

    final id = await form().save();
    final row = await db.select(db.orders).getSingle();
    expect(row.id, id);
    expect(row.totalCents, 5427);
    expect(row.syncStatus, 'pending');
  });

  test('R4: produto inativo não pode ser adicionado', () {
    final inativo = Product.fromJson(productJson(uuid: 'x', active: false));

    expect(form().addProduct(inativo), contains('inativo'));
    expect(read().lines, isEmpty);
  });

  test('R4: adicionar o mesmo produto soma a quantidade', () {
    form()
      ..addProduct(cafe)
      ..addProduct(cafe);

    expect(read().lines.single.quantity, 2);
  });

  test('R4: erros só aparecem depois de tentar salvar', () {
    expect(read().errors.isEmpty, isTrue);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';
import 'package:pedidos_em_campo/core/network/api_failure.dart';
import 'package:pedidos_em_campo/features/customers/data/customers_api.dart';
import 'package:pedidos_em_campo/features/customers/data/customers_repository.dart';
import 'package:pedidos_em_campo/features/customers/domain/customer.dart';
import 'package:pedidos_em_campo/features/products/data/products_api.dart';
import 'package:pedidos_em_campo/features/products/data/products_repository.dart';
import 'package:pedidos_em_campo/features/products/domain/product.dart';

import '../../helpers/fixtures.dart';
import '../../helpers/test_database.dart';

class _MockCustomersApi extends Mock implements CustomersApi {}

class _MockProductsApi extends Mock implements ProductsApi {}

void main() {
  late AppDatabase db;
  late _MockCustomersApi customersApi;
  late _MockProductsApi productsApi;
  late CustomersRepository customers;
  late ProductsRepository products;

  setUp(() {
    db = createTestDatabase();
    customersApi = _MockCustomersApi();
    productsApi = _MockProductsApi();
    customers = CustomersRepository(db, customersApi);
    products = ProductsRepository(db, productsApi);
  });

  tearDown(() => db.close());

  test('R5: clientes e produtos são substituídos em transação', () async {
    when(() => customersApi.fetchAll()).thenAnswer(
      (_) async => [Customer.fromJson(customerJson(uuid: 'antigo'))],
    );
    await customers.refresh();

    when(() => customersApi.fetchAll()).thenAnswer(
      (_) async => [
        Customer.fromJson(customerJson(uuid: 'novo-1')),
        Customer.fromJson(customerJson(uuid: 'novo-2')),
      ],
    );
    await customers.refresh();

    final saved = await customers.watchAll().first;
    expect(saved.map((c) => c.uuid), unorderedEquals(['novo-1', 'novo-2']));

    when(() => productsApi.fetchAll())
        .thenAnswer((_) async => [Product.fromJson(productJson())]);
    await products.refresh();
    expect(await db.select(db.products).get(), hasLength(1));
  });

  test('R5: falha ao baixar o catálogo mantém o que estava salvo', () async {
    when(() => customersApi.fetchAll())
        .thenAnswer((_) async => [Customer.fromJson(customerJson())]);
    await customers.refresh();
    when(() => customersApi.fetchAll()).thenThrow(const NetworkFailure());

    await expectLater(customers.refresh(), throwsA(isA<NetworkFailure>()));

    expect(await customers.watchAll().first, hasLength(1));
  });

  test('R5: produtos inativos ficam guardados', () async {
    when(() => productsApi.fetchAll()).thenAnswer(
      (_) async => [
        Product.fromJson(productJson(uuid: 'ativo')),
        Product.fromJson(productJson(uuid: 'inativo', active: false)),
      ],
    );

    await products.refresh();

    expect(await db.select(db.products).get(), hasLength(2));
    final selectable = await products.watchActive().first;
    expect(selectable.map((p) => p.uuid), ['ativo']);
    expect(selectable.single.priceCents, 1890);
  });
}

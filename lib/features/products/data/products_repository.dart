import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/product.dart';
import 'products_api.dart';

/// Catálogo de produtos guardado no aparelho (research.md §7).
class ProductsRepository {
  ProductsRepository(this._db, this._api);

  final AppDatabase _db;
  final ProductsApi _api;

  /// Substitui o catálogo em transação. Inativos ficam guardados para exibir
  /// pedidos antigos, mas não são selecionáveis.
  Future<void> refresh() async {
    final products = await _api.fetchAll();
    await _db.transaction(() async {
      await _db.delete(_db.products).go();
      await _db.batch(
        (batch) => batch.insertAll(_db.products, [
          for (final product in products) product.toCompanion(),
        ]),
      );
    });
  }

  /// Somente produtos com `products.active = true` (FR-015).
  Stream<List<Product>> watchActive() =>
      (_db.select(_db.products)
            ..where((p) => p.active.equals(true))
            ..orderBy([(p) => OrderingTerm.asc(p.name)]))
          .watch()
          .map((rows) => rows.map(Product.fromRow).toList());
}

final productsRepositoryProvider = Provider<ProductsRepository>(
  (ref) => ProductsRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(productsApiProvider),
  ),
);

import 'package:drift/drift.dart';

/// Espelho de `GET /candidate/customers` (data-model.md `customers.*`).
@DataClassName('CustomerRow')
class Customers extends Table {
  TextColumn get uuid => text()();
  TextColumn get name => text()();
  TextColumn get document => text()();
  TextColumn get city => text()();
  TextColumn get state => text()();
  TextColumn get phone => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {uuid};
}

/// Espelho de `GET /candidate/products`, incluindo inativos
/// (data-model.md `products.unit`, `products.price_cents`, `products.active`).
@DataClassName('ProductRow')
class Products extends Table {
  TextColumn get uuid => text()();
  TextColumn get sku => text()();
  TextColumn get name => text()();

  /// `UN`, `BOX` ou `KG`.
  TextColumn get unit => text()();
  IntColumn get priceCents => integer()();

  /// Só produtos ativos entram em itens novos (FR-015).
  BoolColumn get active => boolean()();

  @override
  Set<Column<Object>> get primaryKey => {uuid};
}

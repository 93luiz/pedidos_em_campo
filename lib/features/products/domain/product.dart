import '../../../core/database/app_database.dart';
import '../../../core/utils/money.dart';

/// Produto do candidato (`ProductResource`); preço em centavos.
class Product {
  const Product({
    required this.uuid,
    required this.sku,
    required this.name,
    required this.unit,
    required this.priceCents,
    required this.active,
  });

  factory Product.fromJson(Map<String, dynamic> json) => Product(
    uuid: json['uuid'] as String,
    sku: json['sku'] as String,
    name: json['name'] as String,
    unit: json['unit'] as String,
    priceCents: parseCents(json['price'] as Object),
    active: json['active'] as bool? ?? true,
  );

  factory Product.fromRow(ProductRow row) => Product(
    uuid: row.uuid,
    sku: row.sku,
    name: row.name,
    unit: row.unit,
    priceCents: row.priceCents,
    active: row.active,
  );

  final String uuid;
  final String sku;
  final String name;

  /// `UN`, `BOX` ou `KG`.
  final String unit;
  final int priceCents;

  /// Só produtos ativos entram em itens novos (FR-015).
  final bool active;

  ProductsCompanion toCompanion() => ProductsCompanion.insert(
    uuid: uuid,
    sku: sku,
    name: name,
    unit: unit,
    priceCents: priceCents,
    active: active,
  );
}

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/money.dart';
import '../../../core/widgets/catalog_picker_page.dart';
import '../data/products_repository.dart';
import '../domain/product.dart';

/// Só produtos ativos são selecionáveis (FR-015).
final activeProductsProvider = StreamProvider<List<Product>>(
  (ref) => ref.watch(productsRepositoryProvider).watchActive(),
);

/// Abre a busca de produtos ativos salvos no aparelho; `null` se cancelar.
Future<Product?> pickProduct(BuildContext context) =>
    Navigator.of(context).push<Product>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => const ProductPickerPage(),
      ),
    );

class ProductPickerPage extends ConsumerWidget {
  const ProductPickerPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      CatalogPickerPage<Product>(
        title: 'Adicionar produto',
        searchHint: 'Nome ou código (SKU)',
        emptyText:
            'Nenhum produto ativo salvo no aparelho. Conecte-se para baixar '
            'o catálogo.',
        provider: activeProductsProvider,
        onRefresh: ref.read(productsRepositoryProvider).refresh,
        matches: (product, query) =>
            product.name.toLowerCase().contains(query) ||
            product.sku.toLowerCase().contains(query),
        itemBuilder: (context, product, onTap) => ListTile(
          onTap: onTap,
          title: Text(product.name),
          subtitle: Text('${product.sku} · ${product.unit}'),
          trailing: Text(formatBrl(product.priceCents)),
        ),
      );
}

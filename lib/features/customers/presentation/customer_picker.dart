import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/catalog_picker_page.dart';
import '../data/customers_repository.dart';
import '../domain/customer.dart';

final customersProvider = StreamProvider<List<Customer>>(
  (ref) => ref.watch(customersRepositoryProvider).watchAll(),
);

/// Abre a busca de clientes salvos no aparelho; `null` se cancelar.
Future<Customer?> pickCustomer(BuildContext context) =>
    Navigator.of(context).push<Customer>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => const CustomerPickerPage(),
      ),
    );

class CustomerPickerPage extends ConsumerWidget {
  const CustomerPickerPage({super.key});

  static String _digits(String value) => value.replaceAll(RegExp(r'\D'), '');

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      CatalogPickerPage<Customer>(
        title: 'Escolher cliente',
        searchHint: 'Nome, CNPJ ou cidade',
        emptyText:
            'Nenhum cliente salvo no aparelho. Conecte-se para baixar a '
            'lista de clientes.',
        provider: customersProvider,
        onRefresh: ref.read(customersRepositoryProvider).refresh,
        matches: (customer, query) {
          final digits = _digits(query);
          return customer.name.toLowerCase().contains(query) ||
              customer.city.toLowerCase().contains(query) ||
              (digits.isNotEmpty &&
                  _digits(customer.document).contains(digits));
        },
        itemBuilder: (context, customer, onTap) => ListTile(
          onTap: onTap,
          title: Text(customer.name),
          subtitle: Text(
            '${customer.document} · ${customer.city}/${customer.state}',
          ),
        ),
      );
}

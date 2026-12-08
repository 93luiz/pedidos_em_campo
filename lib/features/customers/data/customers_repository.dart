import 'package:drift/drift.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../domain/customer.dart';
import 'customers_api.dart';

/// Catálogo de clientes guardado no aparelho (research.md §7).
class CustomersRepository {
  CustomersRepository(this._db, this._api);

  final AppDatabase _db;
  final CustomersApi _api;

  /// Baixa tudo e só então substitui, em uma transação: falha de rede no
  /// meio não deixa o catálogo pela metade.
  Future<void> refresh() async {
    final customers = await _api.fetchAll();
    await _db.transaction(() async {
      await _db.delete(_db.customers).go();
      await _db.batch(
        (batch) => batch.insertAll(_db.customers, [
          for (final customer in customers) customer.toCompanion(),
        ]),
      );
    });
  }

  Stream<List<Customer>> watchAll() =>
      (_db.select(_db.customers)..orderBy([(c) => OrderingTerm.asc(c.name)]))
          .watch()
          .map((rows) => rows.map(Customer.fromRow).toList());
}

final customersRepositoryProvider = Provider<CustomersRepository>(
  (ref) => CustomersRepository(
    ref.watch(appDatabaseProvider),
    ref.watch(customersApiProvider),
  ),
);

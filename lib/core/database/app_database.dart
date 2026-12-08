import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'tables/catalog_tables.dart';
import 'tables/order_tables.dart';
import 'tables/sync_queue_table.dart';

export 'tables/catalog_tables.dart';
export 'tables/order_tables.dart';
export 'tables/sync_queue_table.dart';

part 'app_database.g.dart';

@DriftDatabase(tables: [Customers, Products, Orders, OrderItems, SyncQueue])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor])
    : super(executor ?? driftDatabase(name: 'pedidos_em_campo'));

  @override
  int get schemaVersion => 1;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );
}

/// Sobrescrito com banco em memória nos testes.
final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

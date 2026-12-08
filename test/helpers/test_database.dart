import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:pedidos_em_campo/core/database/app_database.dart';

/// Banco SQLite em memória, isolado por teste.
AppDatabase createTestDatabase() {
  // Vários bancos em memória por isolate são intencionais nos testes.
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(NativeDatabase.memory());
}

/// Insere um pedido mínimo para testes de banco e fila.
Future<void> insertTestOrder(
  AppDatabase db, {
  String id = 'local-1',
  String userUuid = 'user-1',
  String? serverUuid,
  String syncStatus = 'pending',
  DateTime? createdAt,
}) async {
  final now = createdAt ?? DateTime.utc(2026, 12, 8, 12);
  await db
      .into(db.orders)
      .insert(
        OrdersCompanion.insert(
          id: id,
          serverUuid: Value(serverUuid),
          userUuid: userUuid,
          customerUuid: 'cust-1',
          customerName: 'Mercado Bom Preço Ltda',
          customerDocument: '11.222.333/0001-81',
          status: 'draft',
          totalCents: 3780,
          syncStatus: syncStatus,
          createdAt: now,
          updatedAt: now,
        ),
      );
}

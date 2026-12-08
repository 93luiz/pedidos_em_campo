import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/network/api_failure.dart';
import '../../auth/domain/session.dart';
import '../../auth/presentation/session_notifier.dart';
import '../../customers/data/customers_repository.dart';
import '../../orders/presentation/orders_list_notifier.dart';
import '../../products/data/products_repository.dart';

/// Atualiza o banco a partir do servidor em segundo plano.
///
/// Roda após o login e ao abrir o app já autenticado, se houver rede:
/// catálogo (clientes e produtos) e a primeira página de pedidos.
/// Falhas não interrompem nada: a interface segue com o que está salvo.
class SyncTrigger {
  SyncTrigger(this._ref);

  final Ref _ref;
  bool _running = false;

  Future<void> run() async {
    if (_running) return;
    final user = _ref.read(currentUserProvider);
    if (user == null) return;
    if (!await _ref.read(connectivityServiceProvider).isOnline()) return;

    _running = true;
    try {
      await Future.wait([
        _quietly(_ref.read(customersRepositoryProvider).refresh),
        _quietly(_ref.read(productsRepositoryProvider).refresh),
        _quietly(_ref.read(ordersListProvider.notifier).refresh),
      ]);
    } finally {
      _running = false;
    }
  }

  static Future<void> _quietly(Future<Object?> Function() task) async {
    try {
      await task();
    } on ApiFailure {
      // Transitório ou sessão expirada (o 401 já levou ao login).
    }
  }
}

final syncTriggerProvider = Provider<SyncTrigger>((ref) {
  final trigger = SyncTrigger(ref);
  ref.listen<AppUser?>(currentUserProvider, (previous, next) {
    if (next != null && next.uuid != previous?.uuid) trigger.run();
  }, fireImmediately: true);
  return trigger;
});

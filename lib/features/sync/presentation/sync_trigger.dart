import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/utils/clock.dart';
import '../../auth/domain/session.dart';
import '../../auth/presentation/session_notifier.dart';
import '../../customers/data/customers_repository.dart';
import '../../orders/presentation/orders_list_notifier.dart';
import '../../products/data/products_repository.dart';
import '../data/sync_queue_dao.dart';
import '../domain/sync_processor.dart';

/// Decide quando sincronizar, sem o vendedor precisar tocar no app.
///
/// - [kick]: envia a fila. Roda ao autenticar, a cada pendência nova, ao
///   voltar ao primeiro plano, quando a conexão volta e no `Timer` do
///   próximo `next_attempt_at`. A conectividade só acelera; o `Timer` garante
///   a retomada mesmo quando o aviso de rede não chega.
/// - [refreshFromServer]: catálogo e primeira página de pedidos, após o
///   login, ao abrir o app e quando a conexão volta.
class SyncTrigger {
  SyncTrigger(this._ref);

  final Ref _ref;
  bool _refreshing = false;
  Timer? _timer;

  String? get _userUuid => _ref.read(currentUserProvider)?.uuid;

  Future<bool> _isOnline() => _ref.read(connectivityServiceProvider).isOnline();

  /// Envia as pendências do usuário logado.
  ///
  /// Não consulta a conectividade antes: o aviso do sistema pode estar
  /// errado (o Simulador iOS, por exemplo, fica preso em "sem rede"), e a
  /// verdade é o resultado da requisição (research.md §11). Sem rede, a
  /// tentativa falha na hora e o backoff reagenda em até 30 s. A próxima
  /// rodada é sempre agendada, mesmo se esta falhar.
  Future<void> kick() async {
    final user = _userUuid;
    if (user == null) return;
    final processor = _ref.read(syncProcessorProvider);
    try {
      await processor.run(user);
    } finally {
      await _scheduleNext(user, processor);
    }
  }

  /// "Tentar agora": libera as entradas em backoff e envia. Devolve quantos
  /// pedidos ainda têm pendências, para a tela avisar.
  Future<int> retryNow() async {
    final user = _userUuid;
    if (user == null) return 0;
    final queue = _ref.read(syncQueueDaoProvider);
    await queue.resetBackoff(user);
    await kick();
    return queue.countPendingForUser(user);
  }

  /// A conexão voltou: o backoff acumulado offline não deve atrasar o envio
  /// (SC-003, primeira pendência em até 30 s).
  Future<void> onReconnected() async {
    final user = _userUuid;
    if (user == null) return;
    await _ref.read(syncQueueDaoProvider).resetBackoff(user);
    await Future.wait([kick(), refreshFromServer()]);
  }

  Future<void> refreshFromServer() async {
    if (_refreshing || _userUuid == null || !await _isOnline()) return;
    _refreshing = true;
    try {
      await Future.wait([
        _quietly(_ref.read(customersRepositoryProvider).refresh),
        _quietly(_ref.read(productsRepositoryProvider).refresh),
        _quietly(_ref.read(ordersListProvider.notifier).refresh),
      ]);
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _scheduleNext(String user, SyncProcessor processor) async {
    _timer?.cancel();
    final wakeUp = await processor.nextWakeUp(user);
    if (wakeUp == null || _userUuid != user) return;
    final delay = wakeUp.difference(_ref.read(clockProvider)().toUtc());
    _timer = Timer(delay.isNegative ? Duration.zero : delay, kick);
  }

  void cancelTimer() => _timer?.cancel();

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
  StreamSubscription<int?>? newEntries;

  ref.listen<AppUser?>(currentUserProvider, (previous, next) {
    newEntries?.cancel();
    trigger.cancelTimer();
    if (next == null) return;
    // A primeira leitura já dispara: abrir o app ou entrar retoma a fila
    // (FR-004). Depois, cada pendência nova dispara o envio.
    newEntries = ref
        .read(syncQueueDaoProvider)
        .watchNewestEntryId(next.uuid)
        .listen((_) => trigger.kick());
    if (next.uuid != previous?.uuid) trigger.refreshFromServer();
  }, fireImmediately: true);

  final reconnected = ref
      .read(connectivityServiceProvider)
      .becameOnline
      .listen((_) => trigger.onReconnected());
  final lifecycle = AppLifecycleListener(onResume: trigger.kick);

  ref.onDispose(() {
    newEntries?.cancel();
    reconnected.cancel();
    lifecycle.dispose();
    trigger.cancelTimer();
  });
  return trigger;
});

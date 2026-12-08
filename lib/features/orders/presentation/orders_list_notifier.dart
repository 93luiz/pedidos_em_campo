import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/network/api_failure.dart';
import '../../auth/presentation/session_notifier.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';

class OrdersListState {
  const OrdersListState({
    this.orders = const [],
    this.isLoading = true,
    this.isLoadingMore = false,
    this.hasMore = true,
    this.isOffline = false,
    this.pageError,
    this.loadError = false,
  });

  final List<Order> orders;

  /// Primeira leitura do banco ainda não chegou.
  final bool isLoading;
  final bool isLoadingMore;
  final bool hasMore;

  /// Chegou ao fim do que está salvo e não há rede para buscar mais.
  final bool isOffline;

  /// Falha ao buscar uma página; os pedidos exibidos continuam.
  final ApiFailure? pageError;

  /// Falha ao ler o banco local.
  final bool loadError;

  bool get isEmpty => !isLoading && !loadError && orders.isEmpty;

  OrdersListState copyWith({
    List<Order>? orders,
    bool? isLoading,
    bool? isLoadingMore,
    bool? hasMore,
    bool? isOffline,
    ApiFailure? Function()? pageError,
    bool? loadError,
  }) => OrdersListState(
    orders: orders ?? this.orders,
    isLoading: isLoading ?? this.isLoading,
    isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    hasMore: hasMore ?? this.hasMore,
    isOffline: isOffline ?? this.isOffline,
    pageError: pageError == null ? this.pageError : pageError(),
    loadError: loadError ?? this.loadError,
  );
}

/// Lista paginada lida do banco (research.md §6).
///
/// Mostra até [_limit] pedidos do stream do drift. No fim da lista, cresce o
/// limite se o banco já tem mais linhas; senão busca a próxima página do
/// servidor, grava e cresce o limite.
class OrdersListNotifier extends Notifier<OrdersListState> {
  static const pageSize = 20;

  int _limit = pageSize;
  int _serverPage = 0;
  int? _lastPage;
  String? _userUuid;
  bool _busy = false;
  StreamSubscription<List<Order>>? _subscription;

  OrdersRepository get _repository => ref.read(ordersRepositoryProvider);

  @override
  OrdersListState build() {
    final user = ref.watch(currentUserProvider);
    ref.onDispose(() => _subscription?.cancel());
    _subscription?.cancel();
    _limit = pageSize;
    _serverPage = 0;
    _lastPage = null;
    _userUuid = user?.uuid;
    if (user == null) {
      return const OrdersListState(isLoading: false, hasMore: false);
    }
    _listen();
    return const OrdersListState();
  }

  void _listen() {
    _subscription?.cancel();
    _subscription = _repository
        .watchOrders(_userUuid!, _limit)
        .listen(
          (orders) => state = state.copyWith(
            orders: orders,
            isLoading: false,
            loadError: false,
          ),
          onError: (Object _) =>
              state = state.copyWith(isLoading: false, loadError: true),
        );
  }

  /// Chamado ao chegar no fim da lista. Com [force], busca no servidor
  /// mesmo que o sistema diga que não há rede (o aviso pode estar errado).
  Future<void> loadMore({bool force = false}) async {
    final user = _userUuid;
    if (user == null || _busy || state.pageError != null) return;
    _busy = true;
    try {
      await _loadMore(user, force: force);
    } finally {
      _busy = false;
    }
  }

  Future<void> _loadMore(String user, {required bool force}) async {
    // Banco antes da API: o que já está salvo aparece sem rede.
    if (await _repository.countOrders(user) > _limit) {
      _limit += pageSize;
      _listen();
      return;
    }
    if (_reachedLastPage) {
      state = state.copyWith(hasMore: false);
      return;
    }
    if (!force && !await ref.read(connectivityServiceProvider).isOnline()) {
      state = state.copyWith(isOffline: true);
      return;
    }

    state = state.copyWith(isLoadingMore: true, isOffline: false);
    try {
      final meta = await _repository.fetchPage(user, _serverPage + 1);
      if (user != _userUuid) return;
      _serverPage = meta.currentPage;
      _lastPage = meta.lastPage;
      _limit += pageSize;
      _listen();
      // Calcula antes: `state` lido antes de um await perderia o que o
      // stream entregou nesse intervalo.
      final hasMore = await _hasMore(user);
      state = state.copyWith(isLoadingMore: false, hasMore: hasMore);
    } on ApiFailure catch (failure) {
      if (user != _userUuid) return;
      state = state.copyWith(isLoadingMore: false, pageError: () => failure);
    }
  }

  /// "Tentar de novo" do rodapé (erro de página ou sem conexão): tenta de
  /// verdade; uma falha de rede vira erro de página com nova tentativa.
  Future<void> retry() {
    state = state.copyWith(pageError: () => null, isOffline: false);
    return loadMore(force: true);
  }

  /// Puxar para atualizar: rebusca a página 1 sem descartar pendências.
  /// Devolve a falha para a tela avisar sem esconder a lista.
  Future<ApiFailure?> refresh() async {
    final user = _userUuid;
    if (user == null) return null;
    try {
      final meta = await _repository.refreshFirstPage(user);
      if (user != _userUuid) return null;
      if (_serverPage == 0) _serverPage = 1;
      _lastPage = meta.lastPage;
      final hasMore = await _hasMore(user);
      state = state.copyWith(
        hasMore: hasMore,
        isOffline: false,
        pageError: () => null,
      );
      return null;
    } on ApiFailure catch (failure) {
      return failure;
    }
  }

  Future<bool> _hasMore(String user) async =>
      !_reachedLastPage || await _repository.countOrders(user) > _limit;

  bool get _reachedLastPage => _lastPage != null && _serverPage >= _lastPage!;
}

final ordersListProvider =
    NotifierProvider<OrdersListNotifier, OrdersListState>(
      OrdersListNotifier.new,
    );

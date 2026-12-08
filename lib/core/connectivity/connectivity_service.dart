import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Só um gatilho: ter interface de rede não garante acesso à API
/// (research.md §11). A verdade é o resultado da requisição.
class ConnectivityService {
  ConnectivityService([Connectivity? connectivity])
    : _connectivity = connectivity ?? Connectivity();

  final Connectivity _connectivity;

  Future<bool> isOnline() async =>
      hasNetwork(await _connectivity.checkConnectivity());

  /// Emite a cada mudança entre "com rede" e "sem rede".
  Stream<bool> get onlineChanges =>
      _connectivity.onConnectivityChanged.map(hasNetwork).distinct();

  /// Emite quando o aparelho passa a ter rede.
  Stream<void> get becameOnline => onlineChanges.where((online) => online);

  static bool hasNetwork(List<ConnectivityResult> results) =>
      results.any((result) => result != ConnectivityResult.none);
}

final connectivityServiceProvider = Provider<ConnectivityService>(
  (ref) => ConnectivityService(),
);

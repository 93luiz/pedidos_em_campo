import 'dart:math';

import 'package:pedidos_em_campo/core/connectivity/connectivity_service.dart';
import 'package:pedidos_em_campo/features/auth/domain/session.dart';

/// Conectividade controlada pelo teste.
class FakeConnectivityService implements ConnectivityService {
  FakeConnectivityService({this.online = true});

  bool online;

  @override
  Future<bool> isOnline() async => online;

  @override
  Stream<bool> get onlineChanges => const Stream.empty();

  @override
  Stream<void> get becameOnline => const Stream.empty();
}

const testSeller = AppUser(
  uuid: 'user-1',
  name: 'Bia Vendedora',
  email: 'bia@exemplo.com',
  type: UserType.seller,
);

/// Espera uma condição assíncrona (streams do drift) sem `sleep` fixo.
Future<void> waitUntil(bool Function() condition) async {
  for (var i = 0; i < 200; i++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw StateError('condição não atingida a tempo');
}

/// Variante assíncrona de [waitUntil] (consultas ao banco).
Future<void> waitUntilAsync(Future<bool> Function() condition) async {
  for (var i = 0; i < 200; i++) {
    if (await condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  throw StateError('condição não atingida a tempo');
}

/// `Random` com valor fixo, para jitter previsível.
class FixedRandom implements Random {
  FixedRandom([this.value = 0]);

  final double value;

  @override
  double nextDouble() => value;

  @override
  int nextInt(int max) => (value * max).floor();

  @override
  bool nextBool() => value >= 0.5;
}

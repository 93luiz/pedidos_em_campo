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

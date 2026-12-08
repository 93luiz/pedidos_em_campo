import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/storage/secure_store.dart';
import '../../../core/utils/clock.dart';
import '../domain/session.dart';
import 'auth_api.dart';

/// Sessão do vendedor. Nunca toca no banco nem na fila (princípio II).
class AuthRepository {
  AuthRepository(this._api, this._store, this._clock);

  final AuthApi _api;
  final SecureStore _store;
  final DateTime Function() _clock;

  /// Entra e guarda a sessão no secure storage. Lança [ApiFailure].
  Future<Session> login({
    required String email,
    required String password,
  }) async {
    final session = await _api.login(email: email, password: password);
    await _store.writeSession(session.toJson());
    return session;
  }

  /// Lê a sessão guardada sem rede: válida entra direto, mesmo offline;
  /// vencida é apagada e leva ao login com motivo.
  Future<SessionState> restore() async {
    final json = await _store.readSession();
    if (json == null) return const SessionState.unauthenticated();

    final Session session;
    try {
      session = Session.fromJson(json);
    } on Object {
      await _store.deleteSession();
      return const SessionState.unauthenticated();
    }

    if (session.isExpiredAt(_clock())) {
      await _store.deleteSession();
      return const SessionState.unauthenticated(SessionEndReason.expired);
    }
    return SessionState.authenticated(session.user);
  }

  /// Logout de melhor esforço: a sessão local some mesmo offline.
  Future<void> logout() async {
    try {
      await _api.logout();
    } on ApiFailure {
      // O token expira sozinho no servidor; sair não pode depender da rede.
    } finally {
      await _store.deleteSession();
    }
  }

  /// Apaga só a sessão; pedidos e fila continuam no banco.
  Future<void> expire() => _store.deleteSession();
}

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => AuthRepository(
    ref.watch(authApiProvider),
    ref.watch(secureStoreProvider),
    ref.watch(clockProvider),
  ),
);

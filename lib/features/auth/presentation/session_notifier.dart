import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_failure.dart';
import '../data/auth_repository.dart';
import '../domain/session.dart';

/// Estado global da sessão; o router redireciona a partir dele.
class SessionNotifier extends Notifier<SessionState> {
  @override
  SessionState build() {
    _restore();
    return const SessionState.unknown();
  }

  AuthRepository get _repository => ref.read(authRepositoryProvider);

  Future<void> _restore() async {
    final restored = await _repository.restore();
    if (ref.mounted && state is SessionUnknown) state = restored;
  }

  /// Devolve a falha para a tela mostrar; `null` quando entrou.
  Future<ApiFailure?> login({
    required String email,
    required String password,
  }) async {
    try {
      final session = await _repository.login(
        email: email.trim(),
        password: password,
      );
      state = SessionState.authenticated(session.user);
      return null;
    } on ApiFailure catch (failure) {
      return failure;
    }
  }

  Future<void> logout() async {
    await _repository.logout();
    state = const SessionState.unauthenticated(SessionEndReason.loggedOut);
  }

  /// Chamado no 401: apaga só o token e volta ao login com motivo.
  Future<void> expire() async {
    await _repository.expire();
    state = const SessionState.unauthenticated(SessionEndReason.expired);
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(
  SessionNotifier.new,
);

/// Usuário logado ou `null`.
final currentUserProvider = Provider<AppUser?>(
  (ref) => switch (ref.watch(sessionProvider)) {
    Authenticated(:final user) => user,
    _ => null,
  },
);

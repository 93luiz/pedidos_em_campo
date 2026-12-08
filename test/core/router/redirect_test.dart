import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/router/app_router.dart';
import 'package:pedidos_em_campo/features/auth/domain/session.dart';

void main() {
  const user = AppUser(
    uuid: 'user-1',
    name: 'Bia Vendedora',
    email: 'bia@exemplo.com',
    type: UserType.seller,
  );

  String? go(SessionState session, String location) =>
      redirectFor(session, Uri.parse(location));

  test('R1: sem sessão vai para /login', () {
    const session = SessionState.unauthenticated();
    expect(go(session, '/pedidos'), '/login');
    expect(go(session, '/pedidos/abc/editar'), '/login');
    expect(go(session, '/login'), isNull);
  });

  test('R1: autenticado em /login vai para /pedidos', () {
    const session = SessionState.authenticated(user);
    expect(go(session, '/login'), '/pedidos');
    expect(go(session, '/'), '/pedidos');
    expect(go(session, '/pedidos/abc'), isNull);
  });

  test('R2: sessão expirada leva ao login com motivo', () {
    const session = SessionState.unauthenticated(SessionEndReason.expired);
    expect(go(session, '/pedidos/novo'), '/login?motivo=sessao-expirada');
    expect(go(session, '/login?motivo=sessao-expirada'), isNull);
  });

  test('R1: sessão ainda sendo lida espera na tela de carregamento', () {
    const session = SessionState.unknown();
    expect(go(session, '/pedidos'), '/');
    expect(go(session, '/'), isNull);
  });
}

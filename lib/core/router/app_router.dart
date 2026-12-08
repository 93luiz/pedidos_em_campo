import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/auth/domain/session.dart';
import '../../features/auth/presentation/login_page.dart';
import '../../features/auth/presentation/session_notifier.dart';
import '../../features/orders/presentation/order_detail_page.dart';
import '../../features/orders/presentation/order_form_page.dart';
import '../../features/orders/presentation/orders_list_page.dart';

abstract final class AppRoutes {
  static const loading = '/';
  static const login = '/login';
  static const orders = '/pedidos';
  static const newOrder = '/pedidos/novo';

  static String order(String id) => '/pedidos/$id';
  static String editOrder(String id) => '/pedidos/$id/editar';
  static String conflict(String id) => '/pedidos/$id/conflito';

  /// Query da tela de login quando a sessão acabou sozinha.
  static const expiredQuery = 'motivo=$expiredReason';
  static const expiredReason = 'sessao-expirada';
}

/// Decide para onde ir a partir da sessão; `null` mantém a rota atual.
///
/// Função pura para ser testada sem widgets.
String? redirectFor(SessionState session, Uri location) {
  final path = location.path;
  final atLogin = path == AppRoutes.login;
  final atLoading = path == AppRoutes.loading;

  return switch (session) {
    SessionUnknown() => atLoading ? null : AppRoutes.loading,
    Unauthenticated(:final reason) when !atLogin =>
      reason == SessionEndReason.expired
          ? '${AppRoutes.login}?${AppRoutes.expiredQuery}'
          : AppRoutes.login,
    Unauthenticated() => null,
    Authenticated() when atLogin || atLoading => AppRoutes.orders,
    Authenticated() => null,
  };
}

/// Cria o router; [readSession] é consultado a cada navegação e
/// [refreshListenable] avisa quando a sessão muda.
GoRouter createRouter({
  required SessionState Function() readSession,
  Listenable? refreshListenable,
}) => GoRouter(
  initialLocation: AppRoutes.loading,
  refreshListenable: refreshListenable,
  redirect: (context, state) => redirectFor(readSession(), state.uri),
  routes: [
    GoRoute(
      path: AppRoutes.loading,
      builder: (context, state) => const _LoadingPage(),
    ),
    GoRoute(
      path: AppRoutes.login,
      builder: (context, state) => LoginPage(
        sessionExpired:
            state.uri.queryParameters['motivo'] == AppRoutes.expiredReason,
      ),
    ),
    GoRoute(
      path: AppRoutes.orders,
      builder: (context, state) => const OrdersListPage(),
      routes: [
        GoRoute(
          path: 'novo',
          builder: (context, state) => const OrderFormPage(),
        ),
        GoRoute(
          path: ':id',
          builder: (context, state) =>
              OrderDetailPage(orderId: state.pathParameters['id']!),
          routes: [
            GoRoute(
              path: 'editar',
              builder: (context, state) =>
                  OrderFormPage(orderId: state.pathParameters['id']),
            ),
            GoRoute(
              path: 'conflito',
              builder: (context, state) =>
                  const _PendingPage(title: 'Resolver conflito'),
            ),
          ],
        ),
      ],
    ),
  ],
);

/// Router do app; refaz o redirect sempre que a sessão muda.
final routerProvider = Provider<GoRouter>((ref) {
  final session = ValueNotifier<SessionState>(ref.read(sessionProvider));
  ref.listen(sessionProvider, (_, next) => session.value = next);
  final router = createRouter(
    readSession: () => session.value,
    refreshListenable: session,
  );
  ref.onDispose(() {
    router.dispose();
    session.dispose();
  });
  return router;
});

class _LoadingPage extends StatelessWidget {
  const _LoadingPage();

  @override
  Widget build(BuildContext context) =>
      const Scaffold(body: Center(child: CircularProgressIndicator()));
}

/// Tela provisória das rotas cujas histórias ainda não foram implementadas.
class _PendingPage extends StatelessWidget {
  const _PendingPage({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(title)),
    body: const Center(child: Text('Em construção')),
  );
}

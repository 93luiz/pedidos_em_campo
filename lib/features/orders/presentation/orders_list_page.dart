import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/utils/money.dart';
import '../../auth/presentation/session_notifier.dart';
import '../../sync/data/sync_queue_dao.dart';
import '../../sync/presentation/sync_trigger.dart';
import '../domain/order.dart';
import '../domain/sync_status.dart';
import 'orders_list_notifier.dart';
import 'widgets/sync_badge.dart';

/// Pendências do usuário logado, observadas no banco.
final pendingCountProvider = StreamProvider<int>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(0);
  return ref.watch(syncQueueDaoProvider).watchPendingCountForUser(user.uuid);
});

class OrdersListPage extends ConsumerStatefulWidget {
  const OrdersListPage({super.key});

  @override
  ConsumerState<OrdersListPage> createState() => _OrdersListPageState();
}

class _OrdersListPageState extends ConsumerState<OrdersListPage> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll.position.extentAfter < 400) {
      ref.read(ordersListProvider.notifier).loadMore();
    }
  }

  Future<void> _refresh() async {
    final failure = await ref.read(ordersListProvider.notifier).refresh();
    if (failure == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Não foi possível atualizar: ${failure.message} '
          'Os pedidos salvos continuam disponíveis.',
        ),
      ),
    );
  }

  Future<void> _retryNow() async {
    final remaining = await ref.read(syncTriggerProvider).retryNow();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          remaining == 0
              ? 'Todas as pendências foram enviadas.'
              : 'Ainda há pendências não enviadas. O app tenta de novo '
                    'sozinho; pedidos com aviso precisam da sua ação.',
        ),
      ),
    );
  }

  Future<void> _logout() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final pending = await ref
        .read(syncQueueDaoProvider)
        .countPendingForUser(user.uuid);
    if (!mounted) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sair da conta?'),
        content: Text(
          pending == 0
              ? 'Seus pedidos continuam salvos neste aparelho.'
              : pending == 1
              ? 'Há 1 pedido com alterações ainda não enviadas. Ele fica '
                    'guardado e será enviado quando você entrar de novo.'
              : 'Há $pending pedidos com alterações ainda não enviadas. Eles '
                    'ficam guardados e serão enviados quando você entrar de '
                    'novo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Sair'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await ref.read(sessionProvider.notifier).logout();
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(ordersListProvider);
    final pending = ref.watch(pendingCountProvider).value ?? 0;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pedidos'),
        actions: [
          if (pending > 0)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: Center(
                child: Tooltip(
                  message: 'Pedidos com alterações não enviadas',
                  child: Chip(
                    avatar: const Icon(Icons.cloud_upload_outlined, size: 18),
                    label: Text('$pending pendente${pending == 1 ? '' : 's'}'),
                    visualDensity: VisualDensity.compact,
                  ),
                ),
              ),
            ),
          if (pending > 0)
            IconButton(
              tooltip: 'Tentar enviar agora',
              icon: const Icon(Icons.sync),
              onPressed: _retryNow,
            ),
          IconButton(
            tooltip: 'Sair',
            icon: const Icon(Icons.logout),
            onPressed: _logout,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.newOrder),
        icon: const Icon(Icons.add),
        label: const Text('Novo pedido'),
      ),
      body: RefreshIndicator(onRefresh: _refresh, child: _body(state)),
    );
  }

  Widget _body(OrdersListState state) {
    if (state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (state.loadError) {
      return _FullMessage(
        icon: Icons.error_outline,
        title: 'Não foi possível abrir os pedidos salvos',
        action: FilledButton(
          onPressed: () => ref.invalidate(ordersListProvider),
          child: const Text('Tentar de novo'),
        ),
      );
    }
    if (state.isEmpty && (!state.hasMore || state.isOffline)) {
      return _FullMessage(
        icon: Icons.receipt_long_outlined,
        title: 'Nenhum pedido por aqui',
        message: state.isOffline
            ? 'Sem conexão e sem pedidos salvos no aparelho. Crie um pedido '
                  'agora ou conecte-se para baixar os seus.'
            : 'Crie o primeiro pedido, mesmo sem internet.',
        action: FilledButton.icon(
          onPressed: () => context.push(AppRoutes.newOrder),
          icon: const Icon(Icons.add),
          label: const Text('Criar pedido'),
        ),
      );
    }

    return ListView.separated(
      controller: _scroll,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 96),
      itemCount: state.orders.length + 1,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        if (index == state.orders.length) return _Footer(state: state);
        final order = state.orders[index];
        return _OrderTile(
          order: order,
          // Conflito abre direto a comparação (SC-006).
          onTap: () => context.push(
            order.syncStatus == SyncStatus.conflict
                ? AppRoutes.conflict(order.id)
                : AppRoutes.order(order.id),
          ),
        );
      },
    );
  }
}

class _OrderTile extends StatelessWidget {
  const _OrderTile({required this.order, required this.onTap});

  final Order order;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      onTap: onTap,
      title: Text(
        order.customerName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text('${order.status.label} · ${formatDate(order.createdAt)}'),
            SyncBadge(status: order.syncStatus),
            if (order.syncError != null)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.report_outlined,
                    size: 16,
                    color: theme.colorScheme.error,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    'Precisa de atenção',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.error,
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(formatBrl(order.totalCents), style: theme.textTheme.titleSmall),
          if (order.isTotalEstimated)
            Text('estimado', style: theme.textTheme.labelSmall),
        ],
      ),
    );
  }
}

/// Rodapé da lista: carregando, erro com nova tentativa, sem conexão ou fim.
class _Footer extends ConsumerWidget {
  const _Footer({required this.state});

  final OrdersListState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final notifier = ref.read(ordersListProvider.notifier);
    final theme = Theme.of(context);

    if (state.pageError case final error?) {
      return _FooterMessage(
        text: 'Não foi possível carregar mais pedidos. ${error.message}',
        action: TextButton(
          onPressed: notifier.retry,
          child: const Text('Tentar de novo'),
        ),
      );
    }
    if (state.isOffline) {
      return _FooterMessage(
        text: 'Sem conexão. Mostrando os pedidos salvos no aparelho.',
        action: TextButton(
          onPressed: notifier.retry,
          child: const Text('Tentar de novo'),
        ),
      );
    }
    if (state.hasMore) {
      // Lista curta que não rola também precisa buscar a próxima página.
      if (!state.isLoadingMore) {
        WidgetsBinding.instance.addPostFrameCallback(
          (_) => notifier.loadMore(),
        );
      }
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        state.orders.isEmpty ? '' : 'Fim da lista',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodySmall,
      ),
    );
  }
}

class _FooterMessage extends StatelessWidget {
  const _FooterMessage({required this.text, required this.action});

  final String text;
  final Widget action;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
    child: Column(
      children: [
        Text(text, textAlign: TextAlign.center),
        action,
      ],
    ),
  );
}

class _FullMessage extends StatelessWidget {
  const _FullMessage({
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Rolável para o "puxar para atualizar" funcionar também aqui.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: ConstrainedBox(
          constraints: BoxConstraints(minHeight: constraints.maxHeight),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 56, color: theme.colorScheme.outline),
                  const SizedBox(height: 16),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium,
                  ),
                  if (message != null) ...[
                    const SizedBox(height: 8),
                    Text(message!, textAlign: TextAlign.center),
                  ],
                  if (action != null) ...[const SizedBox(height: 24), action!],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

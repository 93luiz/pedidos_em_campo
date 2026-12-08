import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/api_failure.dart';
import '../../../core/utils/money.dart';
import '../../auth/presentation/session_notifier.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';
import '../domain/order_conflict.dart';
import '../domain/order_draft.dart';

final orderConflictProvider = StreamProvider.autoDispose
    .family<OrderConflict?, String>(
      (ref, id) => ref.watch(ordersRepositoryProvider).watchConflict(id),
    );

/// Compara a versão do aparelho com a do servidor e resolve com um toque
/// (US5, SC-006: no máximo 2 toques a partir da lista).
class ConflictPage extends ConsumerStatefulWidget {
  const ConflictPage({super.key, required this.orderId});

  final String orderId;

  @override
  ConsumerState<ConflictPage> createState() => _ConflictPageState();
}

class _ConflictPageState extends ConsumerState<ConflictPage> {
  bool _busy = false;
  String? _fetchError;

  Future<void> _run(
    Future<void> Function(OrdersRepository repository) action,
    String done,
  ) async {
    final user = ref.read(currentUserProvider);
    if (user == null || _busy) return;
    setState(() => _busy = true);
    try {
      await action(ref.read(ordersRepositoryProvider));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      context.pop();
    } on ApiFailure catch (failure) {
      _showError('Não foi possível falar com o servidor. ${failure.message}');
    } on OrderWriteException catch (error) {
      _showError(error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _refetch() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    setState(() {
      _busy = true;
      _fetchError = null;
    });
    try {
      await ref
          .read(ordersRepositoryProvider)
          .refetchSnapshot(user, widget.orderId);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _fetchError = failure.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final conflict = ref.watch(orderConflictProvider(widget.orderId));
    final user = ref.watch(currentUserProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Resolver conflito'),
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: switch (conflict) {
        AsyncData(value: final value?) => _ConflictView(
          conflict: value,
          fetchError: _fetchError,
          onRefetch: _busy ? null : _refetch,
        ),
        AsyncData() => const _Centered(
          text: 'Este pedido não está mais em conflito.',
        ),
        AsyncError() => _Centered(
          text: 'Não foi possível abrir o conflito.',
          action: FilledButton(
            onPressed: () =>
                ref.invalidate(orderConflictProvider(widget.orderId)),
            child: const Text('Tentar de novo'),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
      bottomNavigationBar: switch (conflict) {
        AsyncData(value: final value?) when user != null => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _run(
                            (repo) =>
                                repo.resolveUseServer(user, value.local.id),
                            'Versão do servidor aplicada.',
                          ),
                    child: const Text('Usar a do servidor'),
                  ),
                ),
                if (value.canKeepMine) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy
                          ? null
                          : () => _run(
                              (repo) =>
                                  repo.resolveKeepMine(user, value.local.id),
                              'Sua versão será reenviada ao servidor.',
                            ),
                      child: const Text('Manter a minha'),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        _ => null,
      },
    );
  }
}

class _ConflictView extends StatelessWidget {
  const _ConflictView({
    required this.conflict,
    required this.fetchError,
    required this.onRefetch,
  });

  final OrderConflict conflict;
  final String? fetchError;
  final VoidCallback? onRefetch;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final server = conflict.server;

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          'Este pedido foi alterado no servidor depois que você o abriu. '
          'Compare as versões e escolha qual fica.',
          style: theme.textTheme.bodyMedium,
        ),
        if (server != null && !conflict.canKeepMine) ...[
          const SizedBox(height: 12),
          Card(
            color: theme.colorScheme.secondaryContainer,
            child: ListTile(
              leading: const Icon(Icons.lock_outline),
              title: Text(
                'No servidor, o pedido já está "${server.status.label}" e não '
                'aceita mais alterações. Só é possível usar a versão do '
                'servidor.',
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        _VersionCard(title: 'Sua versão (no aparelho)', order: conflict.local),
        const SizedBox(height: 12),
        if (server != null)
          _VersionCard(title: 'Versão do servidor', order: server)
        else
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Versão do servidor',
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    fetchError == null
                        ? 'Ainda não foi possível buscar a versão do servidor.'
                        : 'Não foi possível buscar a versão do servidor. '
                              '$fetchError',
                  ),
                  const SizedBox(height: 8),
                  FilledButton.tonal(
                    onPressed: onRefetch,
                    child: const Text('Buscar versão do servidor'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _VersionCard extends StatelessWidget {
  const _VersionCard({required this.title, required this.order});

  final String title;
  final Order order;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleMedium),
            const Divider(),
            _Field('Cliente', order.customerName),
            _Field('Status', order.status.label),
            _Field('Observação', order.notes ?? '—'),
            const SizedBox(height: 8),
            Text('Itens', style: theme.textTheme.labelLarge),
            if (order.items.isEmpty)
              const Text('Itens não baixados neste aparelho.')
            else
              for (final item in order.items)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('${item.quantity} × ${item.productName}'),
                      ),
                      Text(formatBrl(item.totalCents)),
                    ],
                  ),
                ),
            const Divider(),
            Row(
              children: [
                Text('Total', style: theme.textTheme.titleSmall),
                const Spacer(),
                Text(
                  formatBrl(order.totalCents),
                  style: theme.textTheme.titleSmall,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 96,
          child: Text(label, style: Theme.of(context).textTheme.labelLarge),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );
}

class _Centered extends StatelessWidget {
  const _Centered({required this.text, this.action});

  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}

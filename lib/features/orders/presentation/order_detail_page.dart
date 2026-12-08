import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/connectivity/connectivity_service.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/router/app_router.dart';
import '../../../core/utils/money.dart';
import '../../auth/presentation/session_notifier.dart';
import '../data/orders_repository.dart';
import '../domain/order.dart';
import '../domain/order_draft.dart';
import '../domain/order_status.dart';
import '../domain/sync_status.dart';
import 'widgets/sync_badge.dart';

/// Pedido e itens lidos do banco; `null` se não existe mais.
final orderDetailProvider = StreamProvider.family<Order?, String>(
  (ref, id) => ref.watch(ordersRepositoryProvider).watchOrder(id),
);

class OrderDetailPage extends ConsumerStatefulWidget {
  const OrderDetailPage({super.key, required this.orderId});

  /// Id local do pedido.
  final String orderId;

  @override
  ConsumerState<OrderDetailPage> createState() => _OrderDetailPageState();
}

class _OrderDetailPageState extends ConsumerState<OrderDetailPage> {
  bool _downloading = false;
  ApiFailure? _downloadError;

  @override
  void initState() {
    super.initState();
    _download();
  }

  /// Atualiza o pedido e os itens a partir do servidor, se houver rede.
  /// Offline, a tela segue mostrando o que está salvo.
  Future<void> _download() async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    if (!await ref.read(connectivityServiceProvider).isOnline()) return;
    if (!mounted) return;

    setState(() {
      _downloading = true;
      _downloadError = null;
    });
    try {
      await ref
          .read(ordersRepositoryProvider)
          .loadDetail(user.uuid, widget.orderId);
    } on ApiFailure catch (failure) {
      if (mounted) setState(() => _downloadError = failure);
    } finally {
      if (mounted) setState(() => _downloading = false);
    }
  }

  Future<void> _changeStatus(Order order, OrderStatus target) async {
    final user = ref.read(currentUserProvider);
    if (user == null) return;
    final (title, body, action) = switch (target) {
      OrderStatus.sent => (
        'Marcar como enviado?',
        'Depois de enviado, o pedido não pode mais ser editado.',
        'Marcar como enviado',
      ),
      _ => (
        'Faturar o pedido?',
        'O pedido faturado não aceita mais alterações.',
        'Faturar',
      ),
    };
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(action),
          ),
        ],
      ),
    );
    if (!(confirmed ?? false)) return;

    try {
      await ref
          .read(ordersRepositoryProvider)
          .changeStatus(user, order.id, target);
    } on OrderWriteException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.message)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = ref.watch(orderDetailProvider(widget.orderId));
    final user = ref.watch(currentUserProvider);
    final order = detail.value;
    final canEdit =
        order != null && OrdersRepository.editBlockedReason(order) == null;
    final transitions = order == null || user == null
        ? const <OrderStatus>[]
        : order.syncStatus == SyncStatus.conflict
        ? const <OrderStatus>[]
        : allowedTransitions(order.status, user, order.sellerUuid);

    return Scaffold(
      bottomNavigationBar: transitions.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Row(
                  children: [
                    for (final target in transitions)
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () => _changeStatus(order!, target),
                          icon: Icon(
                            target == OrderStatus.sent
                                ? Icons.send_outlined
                                : Icons.receipt_outlined,
                          ),
                          label: Text(
                            target == OrderStatus.sent
                                ? 'Marcar como enviado'
                                : 'Faturar pedido',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
      appBar: AppBar(
        title: const Text('Pedido'),
        actions: [
          if (canEdit)
            IconButton(
              tooltip: 'Editar',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => context.push(AppRoutes.editOrder(order.id)),
            ),
        ],
        bottom: _downloading
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: switch (detail) {
        AsyncData(value: final order?) => _OrderView(
          order: order,
          downloading: _downloading,
          downloadError: _downloadError,
          onRetry: _download,
        ),
        AsyncData() => const _Message(
          icon: Icons.search_off,
          text:
              'Pedido não encontrado. Ele pode ter sido excluído no servidor.',
        ),
        AsyncError() => _Message(
          icon: Icons.error_outline,
          text: 'Não foi possível abrir este pedido.',
          action: FilledButton(
            onPressed: () =>
                ref.invalidate(orderDetailProvider(widget.orderId)),
            child: const Text('Tentar de novo'),
          ),
        ),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }
}

class _OrderView extends StatelessWidget {
  const _OrderView({
    required this.order,
    required this.downloading,
    required this.downloadError,
    required this.onRetry,
  });

  final Order order;
  final bool downloading;
  final ApiFailure? downloadError;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasItems = order.items.isNotEmpty;

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
      children: [
        Text(order.customerName, style: theme.textTheme.titleLarge),
        Text(order.customerDocument, style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Chip(label: Text(order.status.label)),
            SyncBadge(status: order.syncStatus),
            Text('Criado em ${formatDate(order.createdAt)}'),
          ],
        ),
        if (order.sellerName case final seller?) ...[
          const SizedBox(height: 4),
          Text('Vendedor: $seller', style: theme.textTheme.bodySmall),
        ],
        if (downloadError case final error?) ...[
          const SizedBox(height: 12),
          Card(
            color: theme.colorScheme.errorContainer,
            child: ListTile(
              leading: const Icon(Icons.cloud_off),
              title: Text(
                'Não foi possível atualizar este pedido. ${error.message}',
              ),
              trailing: TextButton(
                onPressed: onRetry,
                child: const Text('Tentar de novo'),
              ),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Text('Itens', style: theme.textTheme.titleMedium),
        const SizedBox(height: 8),
        if (hasItems)
          for (final item in order.items)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(item.productName),
              subtitle: Text(
                '${item.quantity} × ${formatBrl(item.unitPriceCents)}',
              ),
              trailing: Text(formatBrl(item.totalCents)),
            )
        else if (downloading)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(child: CircularProgressIndicator()),
          )
        else
          const Card(
            child: ListTile(
              leading: Icon(Icons.wifi_off),
              title: Text('Itens ainda não baixados'),
              subtitle: Text(
                'Conecte-se uma vez para baixar os itens deste pedido. '
                'Depois eles ficam disponíveis mesmo sem internet, e o '
                'rascunho pode ser editado.',
              ),
            ),
          ),
        const Divider(height: 32),
        Row(
          children: [
            Text('Total', style: theme.textTheme.titleMedium),
            const Spacer(),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatBrl(order.totalCents),
                  style: theme.textTheme.titleMedium,
                ),
                if (order.isTotalEstimated)
                  Text(
                    'estimado com os preços salvos',
                    style: theme.textTheme.labelSmall,
                  ),
              ],
            ),
          ],
        ),
        if (order.notes case final notes? when notes.isNotEmpty) ...[
          const SizedBox(height: 24),
          Text('Observação', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(notes),
        ],
      ],
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    ),
  );
}

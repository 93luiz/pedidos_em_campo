import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/router/app_router.dart';
import '../../../core/utils/money.dart';
import '../../customers/presentation/customer_picker.dart';
import '../../products/presentation/product_picker.dart';
import '../../sync/presentation/sync_trigger.dart';
import '../domain/order_draft.dart';
import 'order_form_notifier.dart';

/// Criação (`orderId == null`) ou edição de um rascunho; funciona offline.
class OrderFormPage extends ConsumerWidget {
  const OrderFormPage({super.key, this.orderId});

  final String? orderId;

  bool get _isNew => orderId == null;

  Future<void> _save(BuildContext context, WidgetRef ref) async {
    final id = await ref.read(orderFormProvider(orderId).notifier).save();
    if (id == null || !context.mounted) return;
    // A correção de um pedido recusado reescreve uma entrada existente, sem
    // criar outra; o envio é disparado aqui.
    ref.read(syncTriggerProvider).kick();

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Pedido salvo no aparelho. Ele será enviado quando houver conexão.',
        ),
      ),
    );
    if (_isNew) {
      context.pushReplacement(AppRoutes.order(id));
    } else {
      context.pop();
    }
  }

  Future<void> _addProduct(BuildContext context, WidgetRef ref) async {
    final product = await pickProduct(context);
    if (product == null || !context.mounted) return;
    final error = ref
        .read(orderFormProvider(orderId).notifier)
        .addProduct(product);
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(orderFormProvider(orderId));
    final title = _isNew ? 'Novo pedido' : 'Editar pedido';

    if (state.isLoading) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }
    if (state.loadError case final error?) {
      return Scaffold(
        appBar: AppBar(title: Text(title)),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.edit_off_outlined, size: 48),
                const SizedBox(height: 16),
                Text(error, textAlign: TextAlign.center),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () => context.pop(),
                  child: const Text('Voltar'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final notifier = ref.read(orderFormProvider(orderId).notifier);
    final errors = state.errors;
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _SectionTitle('Cliente', error: errors.customer),
          Card(
            child: ListTile(
              leading: const Icon(Icons.storefront_outlined),
              title: Text(state.customer?.name ?? 'Escolher cliente'),
              subtitle: state.customer == null
                  ? null
                  : Text(state.customer!.document),
              trailing: const Icon(Icons.chevron_right),
              onTap: () async {
                final customer = await pickCustomer(context);
                if (customer != null) notifier.selectCustomer(customer);
              },
            ),
          ),
          const SizedBox(height: 16),
          _SectionTitle(
            'Itens (${state.lines.length}/${OrderLimits.maxItems})',
            error: errors.items,
          ),
          for (final (index, line) in state.lines.indexed)
            _LineTile(
              key: ValueKey(line.productUuid),
              line: line,
              error: errors.quantities[index],
              onQuantity: (value) => notifier.setQuantity(index, value),
              onRemove: () => notifier.removeLine(index),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: state.lines.length >= OrderLimits.maxItems
                  ? null
                  : () => _addProduct(context, ref),
              icon: const Icon(Icons.add),
              label: const Text('Adicionar produto'),
            ),
          ),
          const SizedBox(height: 16),
          TextFormField(
            initialValue: state.notes,
            minLines: 2,
            maxLines: 5,
            maxLength: OrderLimits.maxNotesLength,
            maxLengthEnforcement: MaxLengthEnforcement.none,
            decoration: InputDecoration(
              labelText: 'Observação (opcional)',
              errorText: errors.notes,
            ),
            onChanged: notifier.setNotes,
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('Total estimado', style: theme.textTheme.titleMedium),
              const Spacer(),
              Text(
                formatBrl(state.totalCents),
                style: theme.textTheme.titleLarge,
              ),
            ],
          ),
          Text(
            'Calculado com os preços salvos no aparelho. O valor final é o '
            'do servidor após a sincronização.',
            style: theme.textTheme.bodySmall,
          ),
          if (state.saveError case final error?) ...[
            const SizedBox(height: 16),
            Text(error, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
          child: FilledButton(
            onPressed: state.isSaving ? null : () => _save(context, ref),
            child: state.isSaving
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Salvar pedido'),
          ),
        ),
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text, {this.error});

  final String text;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text, style: theme.textTheme.titleMedium),
          if (error != null)
            Text(
              error!,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.error,
              ),
            ),
        ],
      ),
    );
  }
}

class _LineTile extends StatefulWidget {
  const _LineTile({
    super.key,
    required this.line,
    required this.error,
    required this.onQuantity,
    required this.onRemove,
  });

  final DraftLine line;
  final String? error;
  final ValueChanged<int> onQuantity;
  final VoidCallback onRemove;

  @override
  State<_LineTile> createState() => _LineTileState();
}

class _LineTileState extends State<_LineTile> {
  late final _quantity = TextEditingController(text: '${widget.line.quantity}');

  @override
  void didUpdateWidget(_LineTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Só reescreve o campo quando a quantidade mudou por fora (o mesmo
    // produto adicionado de novo), sem atrapalhar a digitação.
    if ((int.tryParse(_quantity.text) ?? 0) != widget.line.quantity) {
      _quantity.text = '${widget.line.quantity}';
    }
  }

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 4, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(line.productName),
                  const SizedBox(height: 4),
                  Text(
                    '${formatBrl(line.unitPriceCents)} cada · '
                    '${formatBrl(line.totalCents)}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            SizedBox(
              width: 96,
              child: TextField(
                controller: _quantity,
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                textAlign: TextAlign.center,
                decoration: InputDecoration(
                  labelText: 'Qtd.',
                  isDense: true,
                  errorText: widget.error,
                  errorMaxLines: 2,
                ),
                onChanged: (value) =>
                    widget.onQuantity(int.tryParse(value) ?? 0),
              ),
            ),
            IconButton(
              tooltip: 'Remover item',
              onPressed: widget.onRemove,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
        ),
      ),
    );
  }
}

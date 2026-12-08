import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/session_notifier.dart';
import '../../customers/domain/customer.dart';
import '../../products/domain/product.dart';
import '../data/orders_repository.dart';
import '../domain/order_draft.dart';

class OrderFormState {
  const OrderFormState({
    this.isLoading = false,
    this.loadError,
    this.customer,
    this.lines = const [],
    this.notes = '',
    this.showErrors = false,
    this.isSaving = false,
    this.saveError,
  });

  /// Lendo o pedido existente do banco.
  final bool isLoading;

  /// O pedido não pode ser aberto para edição (motivo em pt-BR).
  final String? loadError;
  final DraftCustomer? customer;
  final List<DraftLine> lines;
  final String notes;

  /// Erros só aparecem depois da primeira tentativa de salvar.
  final bool showErrors;
  final bool isSaving;
  final String? saveError;

  OrderDraft get draft =>
      OrderDraft(customer: customer, lines: lines, notes: notes);

  OrderDraftErrors get errors =>
      showErrors ? validateDraft(draft) : const OrderDraftErrors();

  /// Total estimado com os preços salvos no aparelho (FR-017).
  int get totalCents => draft.totalCents;

  OrderFormState copyWith({
    bool? isLoading,
    String? Function()? loadError,
    DraftCustomer? customer,
    List<DraftLine>? lines,
    String? notes,
    bool? showErrors,
    bool? isSaving,
    String? Function()? saveError,
  }) => OrderFormState(
    isLoading: isLoading ?? this.isLoading,
    loadError: loadError == null ? this.loadError : loadError(),
    customer: customer ?? this.customer,
    lines: lines ?? this.lines,
    notes: notes ?? this.notes,
    showErrors: showErrors ?? this.showErrors,
    isSaving: isSaving ?? this.isSaving,
    saveError: saveError == null ? this.saveError : saveError(),
  );
}

/// Formulário de pedido; o argumento é o id local (`null` = novo pedido).
class OrderFormNotifier extends Notifier<OrderFormState> {
  OrderFormNotifier(this.orderId);

  final String? orderId;

  OrdersRepository get _repository => ref.read(ordersRepositoryProvider);

  @override
  OrderFormState build() {
    if (orderId == null) return const OrderFormState();
    _load(orderId!);
    return const OrderFormState(isLoading: true);
  }

  Future<void> _load(String id) async {
    try {
      final order = await _repository.watchOrder(id).first;
      if (!ref.mounted) return;
      if (order == null) {
        state = state.copyWith(
          isLoading: false,
          loadError: () => 'Pedido não encontrado no aparelho.',
        );
        return;
      }
      final blocked = OrdersRepository.editBlockedReason(order);
      state = state.copyWith(
        isLoading: false,
        loadError: () => blocked,
        customer: DraftCustomer(
          uuid: order.customerUuid,
          name: order.customerName,
          document: order.customerDocument,
        ),
        lines: [
          for (final item in order.items)
            DraftLine(
              productUuid: item.productUuid,
              productName: item.productName,
              unitPriceCents: item.unitPriceCents,
              quantity: item.quantity,
            ),
        ],
        notes: order.notes ?? '',
      );
    } on Object {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        loadError: () => 'Não foi possível abrir o pedido.',
      );
    }
  }

  void selectCustomer(Customer customer) => state = state.copyWith(
    customer: DraftCustomer(
      uuid: customer.uuid,
      name: customer.name,
      document: customer.document,
    ),
  );

  /// Adiciona o produto com quantidade 1, ou soma 1 se já está no pedido.
  /// Devolve o erro quando o produto não pode entrar.
  String? addProduct(Product product) {
    if (!product.active) {
      return 'Produto inativo não pode ser adicionado.';
    }
    final index = state.lines.indexWhere(
      (line) => line.productUuid == product.uuid,
    );
    if (index >= 0) {
      final line = state.lines[index];
      setQuantity(index, line.quantity + 1);
      return null;
    }
    state = state.copyWith(
      lines: [
        ...state.lines,
        DraftLine(
          productUuid: product.uuid,
          productName: product.name,
          unitPriceCents: product.priceCents,
          quantity: 1,
        ),
      ],
    );
    return null;
  }

  void setQuantity(int index, int quantity) {
    final lines = [...state.lines];
    lines[index] = lines[index].withQuantity(quantity);
    state = state.copyWith(lines: lines);
  }

  void removeLine(int index) =>
      state = state.copyWith(lines: [...state.lines]..removeAt(index));

  void setNotes(String notes) => state = state.copyWith(notes: notes);

  /// Valida e grava. Devolve o id local salvo, ou `null` se algo impediu.
  Future<String?> save() async {
    final user = ref.read(currentUserProvider);
    if (user == null || state.isSaving) return null;

    state = state.copyWith(showErrors: true, saveError: () => null);
    if (!validateDraft(state.draft).isEmpty) return null;

    state = state.copyWith(isSaving: true);
    try {
      final id = orderId;
      if (id == null) {
        return await _repository.createDraft(user, state.draft);
      }
      await _repository.updateDraft(user, id, state.draft);
      return id;
    } on OrderWriteException catch (error) {
      if (ref.mounted) state = state.copyWith(saveError: () => error.message);
      return null;
    } on OrderValidationException {
      return null;
    } finally {
      if (ref.mounted) state = state.copyWith(isSaving: false);
    }
  }
}

final orderFormProvider = NotifierProvider.autoDispose
    .family<OrderFormNotifier, OrderFormState, String?>(OrderFormNotifier.new);

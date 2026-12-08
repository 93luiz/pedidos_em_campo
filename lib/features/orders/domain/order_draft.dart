/// Limites de data-model.md (validação no formulário e no repositório).
abstract final class OrderLimits {
  static const minItems = 1;
  static const maxItems = 100;

  /// data-model.md `order_items.quantity`.
  static const minQuantity = 1;
  static const maxQuantity = 9999;

  /// data-model.md `orders.notes`.
  static const maxNotesLength = 1000;
}

/// Item em edição; nome e preço vêm do catálogo local no momento da escolha.
class DraftLine {
  const DraftLine({
    required this.productUuid,
    required this.productName,
    required this.unitPriceCents,
    required this.quantity,
  });

  final String productUuid;
  final String productName;
  final int unitPriceCents;
  final int quantity;

  int get totalCents => unitPriceCents * quantity;

  DraftLine withQuantity(int value) => DraftLine(
    productUuid: productUuid,
    productName: productName,
    unitPriceCents: unitPriceCents,
    quantity: value,
  );
}

/// Cliente escolhido, com os dados desnormalizados que o pedido guarda.
class DraftCustomer {
  const DraftCustomer({
    required this.uuid,
    required this.name,
    required this.document,
  });

  final String uuid;
  final String name;
  final String document;
}

/// Conteúdo editável de um pedido em rascunho.
class OrderDraft {
  const OrderDraft({required this.customer, required this.lines, this.notes});

  final DraftCustomer? customer;
  final List<DraftLine> lines;
  final String? notes;

  /// Total estimado com os preços conhecidos no aparelho (FR-017).
  int get totalCents => lines.fold(0, (sum, line) => sum + line.totalCents);

  /// Observação sem espaços nas pontas; vazia vira `null`.
  String? get normalizedNotes {
    final trimmed = notes?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }
}

/// Erros por campo, prontos para a tela.
class OrderDraftErrors {
  const OrderDraftErrors({
    this.customer,
    this.items,
    this.quantities = const {},
    this.notes,
  });

  final String? customer;
  final String? items;

  /// Índice da linha → mensagem.
  final Map<int, String> quantities;
  final String? notes;

  bool get isEmpty =>
      customer == null && items == null && quantities.isEmpty && notes == null;
}

OrderDraftErrors validateDraft(OrderDraft draft) {
  final lines = draft.lines;
  return OrderDraftErrors(
    customer: draft.customer == null ? 'Escolha um cliente.' : null,
    items: lines.length < OrderLimits.minItems
        ? 'Adicione ao menos um item.'
        : lines.length > OrderLimits.maxItems
        ? 'O pedido pode ter no máximo ${OrderLimits.maxItems} itens.'
        : null,
    quantities: {
      for (final (index, line) in lines.indexed)
        if (line.quantity < OrderLimits.minQuantity ||
            line.quantity > OrderLimits.maxQuantity)
          index: 'Quantidade de 1 a 9.999.',
    },
    notes: (draft.notes?.trim().length ?? 0) > OrderLimits.maxNotesLength
        ? 'A observação pode ter no máximo '
              '${OrderLimits.maxNotesLength} caracteres.'
        : null,
  );
}

/// Rascunho recusado pela validação; nada foi salvo.
class OrderValidationException implements Exception {
  const OrderValidationException(this.errors);

  final OrderDraftErrors errors;
}

/// Escrita recusada por regra de negócio; nada foi salvo.
class OrderWriteException implements Exception {
  const OrderWriteException(this.message);

  /// Mensagem pt-BR para a tela.
  final String message;

  @override
  String toString() => 'OrderWriteException: $message';
}

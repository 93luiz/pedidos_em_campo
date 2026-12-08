import 'dart:convert';

import 'sync_operation.dart';

enum SyncErrorKind {
  /// 422: dado inválido (ex.: produto removido); o vendedor pode corrigir.
  validation,

  /// 403: perfil sem permissão.
  forbidden,

  /// 404: o pedido foi excluído no servidor; só resta descartar.
  notFound,
}

/// Motivo pelo qual o servidor recusou a pendência de um pedido
/// (data-model.md `orders.sync_error`, guardado como JSON).
class SyncError {
  const SyncError({
    required this.kind,
    required this.operation,
    required this.message,
    this.fieldErrors = const {},
  });

  factory SyncError.fromJson(Map<String, dynamic> json) => SyncError(
    kind: SyncErrorKind.values.byName(json['kind'] as String),
    operation: SyncOperation.fromDb(json['operation'] as String),
    message: json['message'] as String,
    fieldErrors: {
      for (final entry
          in (json['errors'] as Map<String, dynamic>? ?? const {}).entries)
        entry.key: (entry.value as List).cast<String>(),
    },
  );

  static SyncError? decode(String? raw) {
    if (raw == null) return null;
    try {
      return SyncError.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      return null;
    }
  }

  final SyncErrorKind kind;

  /// Operação recusada (a cabeça da fila do pedido).
  final SyncOperation operation;
  final String message;
  final Map<String, List<String>> fieldErrors;

  /// "Corrigir" só faz sentido para criação/edição recusada por dado
  /// inválido; status recusado e pedido excluído só podem ser descartados.
  bool get canFix => kind != SyncErrorKind.notFound && operation.isCoalescible;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'operation': operation.name,
    'message': message,
    'errors': fieldErrors,
  };

  String encode() => jsonEncode(toJson());
}

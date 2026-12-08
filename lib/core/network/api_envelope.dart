/// Leitura do envelope `{status, message, data, meta?}` da API.
library;

class PageMeta {
  const PageMeta({required this.currentPage, required this.lastPage});

  factory PageMeta.fromJson(Map<String, dynamic> json) => PageMeta(
    currentPage: (json['current_page'] as num?)?.toInt() ?? 1,
    lastPage: (json['last_page'] as num?)?.toInt() ?? 1,
  );

  final int currentPage;
  final int lastPage;

  bool get hasMore => currentPage < lastPage;
}

class ApiPage<T> {
  const ApiPage({required this.items, required this.meta});

  final List<T> items;
  final PageMeta meta;
}

/// Extrai `data` como objeto.
Map<String, dynamic> parseData(Object? body) {
  final data = _envelope(body)['data'];
  if (data is! Map<String, dynamic>) {
    throw const FormatException('Resposta sem objeto em "data"');
  }
  return data;
}

/// Extrai `data` como lista e `meta` da paginação.
ApiPage<T> parsePage<T>(
  Object? body,
  T Function(Map<String, dynamic> json) fromJson,
) {
  final envelope = _envelope(body);
  final data = envelope['data'];
  if (data is! List) {
    throw const FormatException('Resposta sem lista em "data"');
  }
  final meta = envelope['meta'];
  return ApiPage(
    items: [
      for (final item in data.cast<Map<String, dynamic>>()) fromJson(item),
    ],
    meta: meta is Map<String, dynamic>
        ? PageMeta.fromJson(meta)
        : const PageMeta(currentPage: 1, lastPage: 1),
  );
}

Map<String, dynamic> _envelope(Object? body) {
  if (body is! Map<String, dynamic>) {
    throw const FormatException('Resposta da API não é um objeto JSON');
  }
  return body;
}

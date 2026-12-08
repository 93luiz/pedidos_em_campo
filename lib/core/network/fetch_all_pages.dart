import 'package:dio/dio.dart';

import 'api_envelope.dart';
import 'api_failure.dart';

/// Baixa todas as páginas de uma listagem (`per_page=100`, o máximo da API).
///
/// Lança [ApiFailure]; quem chama só grava se tudo chegou.
Future<List<T>> fetchAllPages<T>(
  Dio dio,
  String path,
  T Function(Map<String, dynamic> json) fromJson,
) => guardApi(() async {
  final items = <T>[];
  var page = 1;
  while (true) {
    final response = await dio.get<Object?>(
      path,
      queryParameters: {'page': page, 'per_page': 100},
    );
    final result = parsePage(response.data, fromJson);
    items.addAll(result.items);
    if (!result.meta.hasMore || result.items.isEmpty) return items;
    page = result.meta.currentPage + 1;
  }
});

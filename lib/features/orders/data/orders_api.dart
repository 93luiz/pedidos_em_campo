import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_envelope.dart';
import '../../../core/network/api_failure.dart';
import '../../../core/network/dio_provider.dart';
import 'mappers.dart';

/// Endpoints de pedidos (contracts/api.md). Lança [ApiFailure].
class OrdersApi {
  OrdersApi(this._dio);

  static const perPage = 20;

  final Dio _dio;

  /// Página da listagem, mais novos primeiro, sem itens.
  Future<ApiPage<ServerOrder>> list(int page) => guardApi(() async {
    final response = await _dio.get<Object?>(
      '/orders',
      queryParameters: {'page': page, 'per_page': perPage},
    );
    return parsePage(response.data, ServerOrder.fromJson);
  });

  /// Pedido completo, com itens.
  Future<ServerOrder> show(String uuid) => guardApi(() async {
    final response = await _dio.get<Object?>('/orders/$uuid');
    return ServerOrder.fromJson(parseData(response.data));
  });
}

final ordersApiProvider = Provider<OrdersApi>(
  (ref) => OrdersApi(ref.watch(dioProvider)),
);

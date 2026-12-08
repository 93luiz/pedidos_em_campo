import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/network/fetch_all_pages.dart';
import '../domain/product.dart';

/// `GET /candidate/products`, todas as páginas, inclusive inativos.
class ProductsApi {
  ProductsApi(this._dio);

  final Dio _dio;

  Future<List<Product>> fetchAll() =>
      fetchAllPages(_dio, '/candidate/products', Product.fromJson);
}

final productsApiProvider = Provider<ProductsApi>(
  (ref) => ProductsApi(ref.watch(dioProvider)),
);

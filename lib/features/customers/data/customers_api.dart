import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/network/fetch_all_pages.dart';
import '../domain/customer.dart';

/// `GET /candidate/customers`, todas as páginas.
class CustomersApi {
  CustomersApi(this._dio);

  final Dio _dio;

  Future<List<Customer>> fetchAll() =>
      fetchAllPages(_dio, '/candidate/customers', Customer.fromJson);
}

final customersApiProvider = Provider<CustomersApi>(
  (ref) => CustomersApi(ref.watch(dioProvider)),
);

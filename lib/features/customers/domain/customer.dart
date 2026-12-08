import 'package:drift/drift.dart' show Value;

import '../../../core/database/app_database.dart';

/// Cliente do candidato (`CustomerResource`).
class Customer {
  const Customer({
    required this.uuid,
    required this.name,
    required this.document,
    required this.city,
    required this.state,
    this.phone,
  });

  factory Customer.fromJson(Map<String, dynamic> json) => Customer(
    uuid: json['uuid'] as String,
    name: json['name'] as String,
    document: json['document'] as String,
    city: json['city'] as String? ?? '',
    state: json['state'] as String? ?? '',
    phone: json['phone'] as String?,
  );

  factory Customer.fromRow(CustomerRow row) => Customer(
    uuid: row.uuid,
    name: row.name,
    document: row.document,
    city: row.city,
    state: row.state,
    phone: row.phone,
  );

  final String uuid;
  final String name;
  final String document;
  final String city;
  final String state;
  final String? phone;

  CustomersCompanion toCompanion() => CustomersCompanion.insert(
    uuid: uuid,
    name: name,
    document: document,
    city: city,
    state: state,
    phone: Value(phone),
  );
}

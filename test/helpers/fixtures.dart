/// Respostas de exemplo da API (formato de docs/api-swagger.json).
library;

Map<String, dynamic> envelope(Object? data, {Map<String, dynamic>? meta}) => {
  'status': 200,
  'message': 'OK',
  'data': data,
  'meta': ?meta,
};

Map<String, dynamic> pageMeta({int currentPage = 1, int lastPage = 1}) => {
  'current_page': currentPage,
  'per_page': 20,
  'total': lastPage * 20,
  'last_page': lastPage,
};

Map<String, dynamic> loginJson({
  String token = 'tok-1',
  String expiresAt = '2026-12-08T20:30:00-03:00',
  String type = 'seller',
}) => {
  'token_type': 'Bearer',
  'access_token': token,
  'expires_at': expiresAt,
  'user': {
    'uuid': 'user-1',
    'name': 'Bia Vendedora',
    'email': 'bia@exemplo.com',
    'type': type,
  },
};

Map<String, dynamic> customerJson({String uuid = 'cust-1'}) => {
  'uuid': uuid,
  'name': 'Mercado Bom Preço Ltda',
  'document': '11.222.333/0001-81',
  'city': 'São Paulo',
  'state': 'SP',
  'phone': null,
};

Map<String, dynamic> productJson({
  String uuid = 'prod-1',
  String price = '18.90',
  bool active = true,
}) => {
  'uuid': uuid,
  'sku': 'CAFE-500',
  'name': 'Café Torrado 500g',
  'unit': 'UN',
  'price': price,
  'active': active,
};

Map<String, dynamic> orderJson({
  String uuid = 'srv-1',
  String status = 'draft',
  int version = 1,
  String total = '37.80',
  bool withItems = true,
  String createdAt = '2026-12-08T09:00:00-03:00',
  String? notes,
}) => {
  'uuid': uuid,
  'status': status,
  'notes': notes,
  'total': total,
  'version': version,
  'customer': {
    'uuid': 'cust-1',
    'name': 'Mercado Bom Preço Ltda',
    'document': '11.222.333/0001-81',
  },
  'seller': {'uuid': 'user-1', 'name': 'Bia Vendedora'},
  if (withItems)
    'items': [
      {
        'product_uuid': 'prod-1',
        'product_name': 'Café Torrado 500g',
        'quantity': 2,
        'unit_price': '18.90',
        'total': '37.80',
        'position': 1,
      },
    ],
  'created_at': createdAt,
  'updated_at': createdAt,
};

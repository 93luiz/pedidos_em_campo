import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Adapter do dio que responde sem rede e guarda as requisições recebidas.
class FakeHttpAdapter implements HttpClientAdapter {
  FakeHttpAdapter(this.respond);

  /// Devolve `(status, corpo JSON, headers)` para cada requisição.
  final (int, Object?, Map<String, List<String>>) Function(
    RequestOptions options,
  )
  respond;

  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body, headers) = respond(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        ...headers,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

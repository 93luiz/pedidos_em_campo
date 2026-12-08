import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Configuração definida só no build (`--dart-define-from-file=env.json`).
///
/// A API key nunca é exibida nem editável no app (constituição, princípio III).
class AppConfig {
  const AppConfig({required this.apiBaseUrl, required this.apiKey});

  /// Lê os valores injetados pelo `--dart-define-from-file`.
  const AppConfig.fromEnvironment()
    : apiBaseUrl = const String.fromEnvironment('API_BASE_URL'),
      apiKey = const String.fromEnvironment('API_KEY');

  final String apiBaseUrl;
  final String apiKey;

  bool get isConfigured => apiBaseUrl.isNotEmpty && apiKey.isNotEmpty;

  /// Base das rotas da API (`/api/v1`).
  String get apiRoot => '${_withoutTrailingSlash(apiBaseUrl)}/api/v1';

  static String _withoutTrailingSlash(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;
}

/// Sobrescrito nos testes; em produção vem do `--dart-define-from-file`.
final appConfigProvider = Provider<AppConfig>(
  (ref) => const AppConfig.fromEnvironment(),
);

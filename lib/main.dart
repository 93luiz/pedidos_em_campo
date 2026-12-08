import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/config/app_config.dart';
import 'core/storage/secure_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const config = AppConfig.fromEnvironment();
  if (!config.isConfigured) {
    runApp(const NotConfiguredApp());
    return;
  }

  // A chave vem só do build; o secure storage é a fonte em execução
  // (princípio III). Uma chave nova no build substitui a antiga.
  final store = SecureStore();
  if (await store.readApiKey() != config.apiKey) {
    await store.writeApiKey(config.apiKey);
  }

  runApp(
    ProviderScope(
      // O backoff é da fila de sincronização, não do Riverpod.
      retry: (_, _) => null,
      overrides: [
        appConfigProvider.overrideWithValue(config),
        secureStoreProvider.overrideWithValue(store),
      ],
      child: const App(),
    ),
  );
}

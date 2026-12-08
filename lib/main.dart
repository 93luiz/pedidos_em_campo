import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  runApp(
    const ProviderScope(
      child: MaterialApp(
        title: 'Pedidos em Campo',
        home: Scaffold(body: Center(child: Text('Pedidos em Campo'))),
      ),
    ),
  );
}

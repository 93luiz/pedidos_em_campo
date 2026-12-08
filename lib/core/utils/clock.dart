import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Relógio injetável: os testes controlam "agora" (expiração, backoff).
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

import 'dart:math';

import '../../../core/network/api_failure.dart';

/// Intervalo entre tentativas: `min(2^attempts × 2 s, 300 s)` mais até 20%
/// de jitter, para vários aparelhos não voltarem todos juntos
/// (contracts/sync-queue.md, regra 5 do consumidor).
class Backoff {
  Backoff({Random? random}) : _random = random ?? Random();

  static const base = Duration(seconds: 2);
  static const max = Duration(seconds: 300);

  final Random _random;

  /// [attempts] já inclui a tentativa que acabou de falhar.
  Duration delayFor(int attempts) {
    // Limita o expoente: 2^8 × 2 s já passa de 300 s.
    final exponential = base * pow(2, attempts.clamp(0, 8)).toInt();
    final capped = exponential > max ? max : exponential;
    final jitter = capped * (0.2 * _random.nextDouble());
    return capped + jitter;
  }

  /// 429 respeita o `Retry-After` do servidor.
  Duration delayAfter(ApiFailure failure, int attempts) => switch (failure) {
    RateLimitedFailure(:final retryAfter?) => retryAfter,
    _ => delayFor(attempts),
  };
}

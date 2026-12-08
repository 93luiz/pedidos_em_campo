import 'dart:math';

import '../../../core/network/api_failure.dart';

/// Intervalo entre tentativas: `min(2^attempts × 2 s, 300 s)` mais até 20%
/// de jitter, para vários aparelhos não voltarem todos juntos; falha de rede
/// tem teto de 30 s (contracts/sync-queue.md, regra 5 do consumidor).
class Backoff {
  Backoff({Random? random}) : _random = random ?? Random();

  static const base = Duration(seconds: 2);
  static const max = Duration(seconds: 300);

  /// Teto para falha de rede: o aviso de conectividade pode não chegar
  /// (Simulador iOS, VPN, portal cativo) e o envio precisa retomar em até
  /// ~30 s depois que a rede volta (SC-003). Sem rede, a tentativa falha na
  /// hora e não pesa no servidor.
  static const networkMax = Duration(seconds: 30);

  final Random _random;

  /// [attempts] já inclui a tentativa que acabou de falhar.
  Duration delayFor(int attempts) {
    // Limita o expoente: 2^8 × 2 s já passa de 300 s.
    final exponential = base * pow(2, attempts.clamp(0, 8)).toInt();
    final capped = exponential > max ? max : exponential;
    final jitter = capped * (0.2 * _random.nextDouble());
    return capped + jitter;
  }

  /// 429 respeita o `Retry-After` do servidor; falha de rede para em
  /// [networkMax].
  Duration delayAfter(ApiFailure failure, int attempts) => switch (failure) {
    RateLimitedFailure(:final retryAfter?) => retryAfter,
    NetworkFailure() => _atMost(delayFor(attempts), networkMax),
    _ => delayFor(attempts),
  };

  static Duration _atMost(Duration value, Duration limit) =>
      value > limit ? limit : value;
}

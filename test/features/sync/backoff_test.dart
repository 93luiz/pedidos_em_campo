import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/network/api_failure.dart';
import 'package:pedidos_em_campo/features/sync/domain/backoff.dart';

import '../../helpers/fakes.dart';

void main() {
  test('R6: intervalo cresce e para em 300 s', () {
    final backoff = Backoff(random: FixedRandom());

    expect(backoff.delayFor(1), const Duration(seconds: 4));
    expect(backoff.delayFor(2), const Duration(seconds: 8));
    expect(backoff.delayFor(5), const Duration(seconds: 64));
    expect(backoff.delayFor(8), const Duration(seconds: 300));
    expect(backoff.delayFor(1000), const Duration(seconds: 300));
  });

  test('R6: jitter soma no máximo 20%', () {
    final backoff = Backoff(random: FixedRandom(0.999999));

    expect(backoff.delayFor(1).inMilliseconds, closeTo(4800, 1));
    expect(backoff.delayFor(20).inMilliseconds, closeTo(360000, 1));
  });

  test('R6: 429 usa Retry-After', () {
    final backoff = Backoff(random: FixedRandom());

    expect(
      backoff.delayAfter(RateLimitedFailure(const Duration(seconds: 42)), 1),
      const Duration(seconds: 42),
    );
    expect(
      backoff.delayAfter(RateLimitedFailure(null), 2),
      const Duration(seconds: 8),
    );
    expect(
      backoff.delayAfter(const ServerFailure(503), 8),
      const Duration(seconds: 300),
    );
  });

  test('R6: falha de rede tenta de novo em no máximo 30 s', () {
    final backoff = Backoff(random: FixedRandom(0.999999));

    expect(
      backoff.delayAfter(const NetworkFailure(), 1).inMilliseconds,
      closeTo(4800, 1),
      reason: 'abaixo do teto, segue o exponencial com jitter',
    );
    expect(
      backoff.delayAfter(const NetworkFailure(), 4),
      const Duration(seconds: 30),
    );
    expect(
      backoff.delayAfter(const NetworkFailure(), 50),
      const Duration(seconds: 30),
    );
  });
}

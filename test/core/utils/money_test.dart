import 'package:flutter_test/flutter_test.dart';
import 'package:pedidos_em_campo/core/utils/money.dart';

void main() {
  group('parseCents', () {
    test('R4: "18.90" vira 1890 centavos', () {
      expect(parseCents('18.90'), 1890);
    });

    test('R4: aceita inteiro, uma casa decimal e número', () {
      expect(parseCents('7'), 700);
      expect(parseCents('0.5'), 50);
      expect(parseCents(18.9), 1890);
      expect(parseCents(3), 300);
    });

    test('R4: texto inválido lança FormatException', () {
      expect(() => parseCents('18,90'), throwsFormatException);
      expect(() => parseCents('1.999'), throwsFormatException);
    });

    test('R4: centavos voltam ao texto da API', () {
      expect(centsToApi(1890), '18.90');
      expect(centsToApi(5), '0.05');
      expect(parseCents(centsToApi(123456)), 123456);
    });
  });

  group('formatBrl', () {
    test('R4: formata R\$ em pt-BR', () {
      expect(formatBrl(123456), r'R$ 1.234,56');
      expect(formatBrl(1890), r'R$ 18,90');
      expect(formatBrl(5), r'R$ 0,05');
      expect(formatBrl(100000000), r'R$ 1.000.000,00');
    });
  });

  group('datas', () {
    test('R4: ISO 8601 com offset vira UTC', () {
      final date = parseApiDate('2026-12-08T10:30:00-03:00');
      expect(date.isUtc, isTrue);
      expect(date, DateTime.utc(2026, 12, 8, 13, 30));
    });

    test('R4: formata dd/MM/aaaa', () {
      expect(formatDate(DateTime(2026, 1, 5, 12)), '05/01/2026');
    });
  });
}

/// Conversões de dinheiro e datas sem `intl` (research.md §12).
///
/// Valores monetários são sempre centavos (`int`) para evitar erro de ponto
/// flutuante; a API envia textos como `"18.90"`.
library;

/// Converte o texto decimal da API (`"18.90"`, `"7"`, `"0.5"`) em centavos.
///
/// Aceita também `num`, porque o contrato de criação de produto usa número.
int parseCents(Object value) {
  if (value is int) return value * 100;
  if (value is num) return (value * 100).round();
  final text = value.toString().trim();
  final match = RegExp(r'^(-?)(\d+)(?:\.(\d{1,2}))?$').firstMatch(text);
  if (match == null) {
    throw FormatException('Valor monetário inválido', text);
  }
  final negative = match.group(1) == '-';
  final reais = int.parse(match.group(2)!);
  final fraction = (match.group(3) ?? '').padRight(2, '0');
  final cents = reais * 100 + int.parse(fraction);
  return negative ? -cents : cents;
}

/// Converte centavos para o texto decimal da API (`1890` → `"18.90"`).
String centsToApi(int cents) {
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  final fraction = (abs % 100).toString().padLeft(2, '0');
  return '$sign${abs ~/ 100}.$fraction';
}

/// Formata centavos em reais no padrão pt-BR (`123456` → `"R$ 1.234,56"`).
String formatBrl(int cents) {
  final sign = cents < 0 ? '-' : '';
  final abs = cents.abs();
  final reais = (abs ~/ 100).toString();
  final fraction = (abs % 100).toString().padLeft(2, '0');
  final grouped = StringBuffer();
  for (var i = 0; i < reais.length; i++) {
    final remaining = reais.length - i;
    grouped.write(reais[i]);
    if (remaining > 1 && remaining % 3 == 1) grouped.write('.');
  }
  return '${sign}R\$ $grouped,$fraction';
}

/// Formata a data no fuso do aparelho como `dd/MM/aaaa`.
String formatDate(DateTime date) {
  final local = date.toLocal();
  final day = local.day.toString().padLeft(2, '0');
  final month = local.month.toString().padLeft(2, '0');
  return '$day/$month/${local.year}';
}

/// Converte ISO 8601 com offset (formato da API) em `DateTime` UTC.
DateTime parseApiDate(String value) => DateTime.parse(value).toUtc();

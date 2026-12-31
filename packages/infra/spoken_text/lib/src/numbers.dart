import 'package:humanizer/humanizer.dart';

final _reference = RegExp(r'\b([A-Z]{2,4})\s*(?=#\d)');
final _number = RegExp(
  r'(?<sign>(?<!\w)[+−-])?'
  r'(?<prefix>[$£€#]|\bversion\s+v?|\bv)?'
  r'(?<value>\d{1,3}(?:,\d{3})+(?:\.\d+)?|\d+(?:\.\d+)*|(?<!\w)\.\d+)'
  r'(?<suffix>\s*%|(?:st|nd|rd|th)\b)?',
  caseSensitive: false,
);
final _letter = RegExp('[a-zA-Z]');

/// Expands numeric expressions without rounding the original decimal digits.
String speakNumbers(String text) => text
    .replaceAllMapped(
      _reference,
      (match) => '${match[1]!.split('').join(' ')} ',
    )
    .replaceAllMapped(_number, (match) => _expand(match as RegExpMatch));

String _expand(RegExpMatch match) {
  final sign = match.namedGroup('sign');
  final prefix = match.namedGroup('prefix')?.toLowerCase();
  final value = match.namedGroup('value')!.replaceAll(',', '');
  final parts = value.split('.');
  final suffix = match.namedGroup('suffix')?.trim();
  final version = prefix?.startsWith('v') ?? false;
  final words = <String>[
    if (sign == '+') 'plus' else if (sign != null) 'negative',
    if (prefix == '#') 'number',
    if (version) 'version',
    if (version || parts.length == 3)
      parts.map(_integer).join(', ')
    else if (parts.length > 3)
      parts.map(_integer).join(' dot ')
    else if (_currencies[prefix] case final currency?)
      currency.read(parts)
    else if (parts.length == 2)
      _decimal(parts)
    else
      _integer(value, ordinal: suffix != null && suffix != '%'),
    if (suffix == '%') 'percent',
  ];
  final input = match.input;
  if (match.start > 0 && _letter.hasMatch(input[match.start - 1])) {
    words.insert(0, '');
  }
  if (match.end < input.length && _letter.hasMatch(input[match.end])) {
    words.add('');
  }
  return words.join(' ');
}

String _integer(String digits, {bool ordinal = false}) {
  if (digits.isEmpty) return 'zero';
  final value = int.tryParse(digits);
  if (value == null || digits.length > 1 && digits.startsWith('0')) {
    return _digits(digits);
  }
  final words = ordinal ? value.toOrdinalWords() : value.toCardinalWords();
  return words.replaceAll('-', ' ');
}

String _digits(String digits) => digits
    .split('')
    .map((digit) => int.parse(digit).toCardinalWords())
    .join(' ');

String _decimal(List<String> parts) =>
    '${_integer(parts.first)} point ${_digits(parts.last)}';

const _currencies = {
  r'$': _Currency('dollar', 'cent', 'cents'),
  '€': _Currency('euro', 'cent', 'cents'),
  '£': _Currency('pound', 'penny', 'pence'),
};

final class _Currency {
  const _Currency(this.unit, this.minor, this.minors);

  final String unit;
  final String minor;
  final String minors;

  String read(List<String> parts) {
    if (parts.length == 2 && parts.last.length > 2) {
      return '${_decimal(parts)} ${unit}s';
    }
    final major = parts.first;
    final cents = parts.length == 1
        ? 0
        : int.parse(parts.last.padRight(2, '0'));
    return [
      if (cents == 0 || major.isNotEmpty && major != '0')
        '${_integer(major)} ${major == '1' ? unit : '${unit}s'}',
      if (cents > 0)
        '${_integer(cents.toString())} ${cents == 1 ? minor : minors}',
    ].join(' and ');
  }
}

/// The label-template placeholder grammar: `${arg}` or `${arg:modifier}`.
final labelPlaceholder = RegExp(r'\$\{([A-Za-z_]\w*)(?::([A-Za-z]+))?\}');

/// A line break and whatever whitespace is padding it.
final _lineBreak = RegExp(r'\s*[\r\n]+\s*');

/// Characters a `truncate` modifier keeps before the ellipsis.
const int truncatedLabelArgumentLength = 64;

/// The argument names [template] substitutes, in first-use order.
///
/// Used to keep only the arguments a stamped label needs, rather than
/// duplicating a call's whole argument map.
Set<String> labelArgumentKeys(String template) => {
  for (final match in labelPlaceholder.allMatches(template)) match.group(1)!,
};

/// [arguments] reduced to the entries [template] substitutes.
Map<String, Object?> labelArgumentsFor(
  String template,
  Map<String, Object?> arguments,
) {
  final keys = labelArgumentKeys(template);
  return {
    for (final entry in arguments.entries)
      if (keys.contains(entry.key)) entry.key: entry.value,
  };
}

/// [value] as a label shows it: flattened to one line, then shaped by
/// [modifier]. A missing value renders empty.
///
/// Modifiers: `basename`, `host`, `quoted`, `truncate`, `lower`. One that
/// cannot apply leaves the flattened value as is.
String resolveLabelArgument(Object? value, String? modifier, {String? name}) {
  if (modifier == 'flag') {
    return name != null && (value == true || value == 'true') ? '[$name] ' : '';
  }
  if (value == null) return '';
  final line = '$value'.replaceAll(_lineBreak, ' ').trim();
  switch (modifier) {
    case 'basename':
      final parts = line.split(RegExp(r'[/\\]')).where((s) => s.isNotEmpty);
      return parts.isEmpty ? line : parts.last;
    case 'host':
      final host = Uri.tryParse(line)?.host ?? '';
      return host.isEmpty ? line : host;
    case 'quoted':
      return '"$line"';
    case 'truncate':
      return line.length <= truncatedLabelArgumentLength
          ? line
          : '${line.substring(0, truncatedLabelArgumentLength)}…';
    case 'lower':
      return line.toLowerCase();
    default:
      return line;
  }
}

/// [template] with each placeholder substituted from [arguments], as plain
/// text.
String renderLabel(String template, Map<String, Object?> arguments) => template
    .replaceAllMapped(
      labelPlaceholder,
      (match) => resolveLabelArgument(
        arguments[(match as RegExpMatch).group(1)],
        match.group(2),
        name: match.group(1),
      ),
    )
    .trim();

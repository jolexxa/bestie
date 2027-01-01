import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

void main() {
  group('resolveLabelArgument', () {
    test('renders a missing value empty', () {
      expect(resolveLabelArgument(null, null), '');
    });

    test('a flag appears only when enabled and named', () {
      expect(resolveLabelArgument(true, 'flag', name: 'gpu'), '[gpu] ');
      expect(resolveLabelArgument('true', 'flag', name: 'gpu'), '[gpu] ');
      expect(resolveLabelArgument(false, 'flag', name: 'gpu'), isEmpty);
      expect(resolveLabelArgument(true, 'flag'), isEmpty);
    });

    test('applies each modifier', () {
      expect(resolveLabelArgument('poodles', 'quoted'), '"poodles"');
      expect(
        resolveLabelArgument('https://example.com/x', 'host'),
        'example.com',
      );
      expect(resolveLabelArgument('LOUD', 'lower'), 'loud');
      expect(resolveLabelArgument('/a/b/c.dart', 'basename'), 'c.dart');
      expect(resolveLabelArgument(r'a\b\c.dart', 'basename'), 'c.dart');
      expect(resolveLabelArgument('x' * 70, 'truncate'), '${'x' * 64}…');
      expect(resolveLabelArgument('short', 'truncate'), 'short');
    });

    test('leaves the value as is when a modifier cannot apply', () {
      expect(resolveLabelArgument('bare', 'basename'), 'bare');
      expect(resolveLabelArgument('///', 'basename'), '///');
      expect(resolveLabelArgument('not a url', 'host'), 'not a url');
      expect(resolveLabelArgument('plain', 'unknown'), 'plain');
      expect(resolveLabelArgument(42, null), '42');
    });

    // A label is one line, wherever it is read: a heredoc or a multi-line
    // script arrives carrying its own breaks and indentation.
    test('flattens a multi-line value onto one line, before truncating', () {
      expect(
        resolveLabelArgument('for i in 1 2; do\r\n  echo one\ndone\n', null),
        'for i in 1 2; do echo one done',
      );
      final truncated = resolveLabelArgument('a\n${'b' * 200}', 'truncate');
      expect(truncated, startsWith('a bbb'));
      expect(truncated, endsWith('…'));
    });
  });

  group('renderLabel', () {
    test('substitutes each placeholder as plain text', () {
      expect(
        renderLabel(r'Ran ${command} in ${dir:basename}', {
          'command': 'ls',
          'dir': '/tmp/work',
        }),
        'Ran ls in work',
      );
    });

    test('drops a missing argument and trims the ends', () {
      expect(renderLabel(r'Ran ${command}', {}), 'Ran');
    });
  });
}

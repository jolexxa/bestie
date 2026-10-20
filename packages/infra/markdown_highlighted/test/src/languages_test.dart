import 'package:markdown_highlighted/markdown_highlighted.dart';
import 'package:test/test.dart';

void main() {
  group('inferLanguageFromPath', () {
    test('returns null for a null path', () {
      expect(inferLanguageFromPath(null), isNull);
    });

    test('returns null for a path without a usable hint', () {
      expect(inferLanguageFromPath('nope'), isNull);
    });

    test('detects language from extension', () {
      expect(inferLanguageFromPath('lib/foo.dart'), 'dart');
      expect(inferLanguageFromPath('src/main.rs'), 'rust');
      expect(inferLanguageFromPath('README.md'), 'markdown');
      expect(inferLanguageFromPath('config.toml'), 'toml');
      expect(inferLanguageFromPath('src/x.h'), 'c');
    });

    test('is case-insensitive', () {
      expect(inferLanguageFromPath('Foo.DART'), 'dart');
    });

    test('detects whole-filename matches before extension fallback', () {
      expect(inferLanguageFromPath('Dockerfile'), 'dockerfile');
      expect(inferLanguageFromPath('path/to/Makefile'), 'makefile');
      expect(inferLanguageFromPath('CMakeLists.txt'), 'cmake');
    });

    test('returns null for an unknown extension', () {
      expect(inferLanguageFromPath('thing.xyz'), isNull);
    });
  });
}

import 'package:best_text/src/decorations/scope_map.dart';
import 'package:test/test.dart';

void main() {
  group('themeScopeFor', () {
    test('renames the scopes whose theme name differs', () {
      expect(themeScopeFor('type.builtin'), 'built_in');
      expect(themeScopeFor('function'), 'title.function');
      expect(themeScopeFor('heading'), 'section');
    });

    test('passes every other scope through', () {
      expect(themeScopeFor('keyword'), 'keyword');
      expect(themeScopeFor('variable.language'), 'variable.language');
    });
  });
}

import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

const _role = RoleColors(
  text: Color(0x111111),
  subtle: Color(0x222222),
  subtleStrong: Color(0x2A2A2A),
  border: Color(0x333333),
  solid: Color(0x444444),
  onSolid: Color(0x555555),
);

void main() {
  group('RoleColors', () {
    test('equal facets are equal', () {
      const same = RoleColors(
        text: Color(0x111111),
        subtle: Color(0x222222),
        subtleStrong: Color(0x2A2A2A),
        border: Color(0x333333),
        solid: Color(0x444444),
        onSolid: Color(0x555555),
      );
      expect(same, _role);
      expect(same.hashCode, _role.hashCode);
    });

    test('one changed facet makes a different role', () {
      const other = RoleColors(
        text: Color(0x111111),
        subtle: Color(0x222222),
        subtleStrong: Color(0x2A2A2A),
        border: Color(0x333333),
        solid: Color(0x444444),
        onSolid: Color(0x000000),
      );
      expect(other, isNot(_role));
    });
  });
}

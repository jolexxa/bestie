import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

void main() {
  group('WidthClass', () {
    test('opens at the classic and the Windows Terminal widths', () {
      expect(WidthClass.s.minColumns, 80);
      expect(WidthClass.m.minColumns, 120);
    });

    test('classifies on the boundary', () {
      expect(WidthClass.at(0), WidthClass.xs);
      expect(WidthClass.at(79), WidthClass.xs);
      expect(WidthClass.at(80), WidthClass.s);
      expect(WidthClass.at(119), WidthClass.s);
      expect(WidthClass.at(120), WidthClass.m);
      expect(WidthClass.at(240), WidthClass.m);
    });

    test('orders narrow to wide', () {
      expect(WidthClass.m.atLeast(WidthClass.s), isTrue);
      expect(WidthClass.s.atLeast(WidthClass.s), isTrue);
      expect(WidthClass.xs.atLeast(WidthClass.s), isFalse);
    });
  });

  group('HeightClass', () {
    test('opens at the Windows Terminal height', () {
      expect(HeightClass.regular.minRows, 30);
    });

    test('classifies on the boundary', () {
      expect(HeightClass.at(1), HeightClass.short);
      expect(HeightClass.at(29), HeightClass.short);
      expect(HeightClass.at(30), HeightClass.regular);
      expect(HeightClass.at(64), HeightClass.regular);
    });
  });

  group('reference sizes', () {
    test('S and M sit exactly on their breakpoints', () {
      expect(
        SizeClass.at(referenceXs),
        const SizeClass(width: WidthClass.xs, height: HeightClass.short),
      );
      expect(
        SizeClass.at(referenceS),
        const SizeClass(width: WidthClass.s, height: HeightClass.short),
      );
      expect(
        SizeClass.at(referenceM),
        const SizeClass(width: WidthClass.m, height: HeightClass.regular),
      );
    });

    test('L and XL are roomier M boards, not classes', () {
      expect(SizeClass.at(referenceL), SizeClass.at(referenceM));
      expect(SizeClass.at(referenceXl), SizeClass.at(referenceM));
    });

    test('the smallest window is XS and Short', () {
      expect(SizeClass.at(referenceTiny), SizeClass.at(referenceXs));
    });
  });
}

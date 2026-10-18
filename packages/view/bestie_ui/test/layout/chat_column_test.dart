import 'package:bestie_ui/bestie_ui.dart';
import 'package:test/test.dart';

/// The widest speaker label, `BESTIE`.
const _labelWidth = 6;

ChatColumn _at(int width, WidthClass widthClass) => chatColumn(
  width: width,
  sidePadding: widthClass.sidePadding,
  labelWidth: _labelWidth,
);

void main() {
  group('chatColumn', () {
    test('hangs the labels at L and centers the measure', () {
      final column = _at(84, WidthClass.m);
      expect(column.hanging, isTrue);
      expect(column.measure, 56);
      expect(column.contentLeft, 14);
      expect(column.barColumn, 12);
      expect(column.labelRight, 10);
      expect(column.contentRight, 70);
    });

    test('caps the measure at XL and keeps it centered', () {
      final column = _at(148, WidthClass.m);
      expect(column.hanging, isTrue);
      expect(column.measure, measureMax);
      expect(column.contentLeft, 24);
    });

    test('keeps the label column inside the left margin when hanging', () {
      for (var width = 84; width <= 200; width++) {
        final column = _at(width, WidthClass.m);
        expect(
          column.contentLeft,
          greaterThanOrEqualTo(sidePaddingM + _labelWidth + speakerGap),
          reason: 'width $width',
        );
        expect(
          column.labelRight - _labelWidth - spinnerSlot,
          greaterThanOrEqualTo(0),
          reason: 'the spinner slot at width $width',
        );
      }
    });

    test('the hanging threshold is exact', () {
      expect(_at(84, WidthClass.m).hanging, isTrue);
      expect(_at(83, WidthClass.m).hanging, isFalse);
    });

    test('runs in at the M split and takes the pane less the padding', () {
      final column = _at(62, WidthClass.m);
      expect(column.hanging, isFalse);
      expect(column.contentLeft, sidePaddingM);
      expect(column.measure, 54);
      expect(column.barColumn, 2);
    });

    test('runs in at S with the bar inside the padding', () {
      final column = _at(78, WidthClass.s);
      expect(column.hanging, isFalse);
      expect(column.measure, 72);
      expect(column.barColumn, 1);
    });

    test('runs in at XS with the bar in the first column', () {
      final column = _at(46, WidthClass.xs);
      expect(column.hanging, isFalse);
      expect(column.measure, 42);
      expect(column.barColumn, 0);
    });

    test('shrinks below the measure floor in a tiny pane', () {
      expect(_at(18, WidthClass.xs).measure, 14);
    });

    test('never goes negative', () {
      expect(_at(3, WidthClass.xs).measure, 0);
    });
  });
}

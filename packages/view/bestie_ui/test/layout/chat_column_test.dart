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
      expect(column.bleed, 14 - sidePaddingM);
    });

    test('bleeds evenly into both margins up to the side padding', () {
      for (final width in [84, 85, 120, 148, 200]) {
        final column = _at(width, WidthClass.m);
        expect(column.contentLeft - column.bleed, sidePaddingM);
        expect(
          width - column.contentRight - column.bleed,
          inInclusiveRange(sidePaddingM, sidePaddingM + 1),
          reason: 'width $width',
        );
      }
    });

    test('never bleeds when the labels run in', () {
      expect(_at(62, WidthClass.m).bleed, 0);
      expect(_at(46, WidthClass.xs).bleed, 0);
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

    test('leaves a blank cell left of the spinner at every size', () {
      for (final widthClass in WidthClass.values) {
        for (var width = 40; width <= 200; width++) {
          final column = _at(width, widthClass);
          if (!column.hanging) continue;
          expect(
            column.labelRight - _labelWidth - pillPadding - spinnerSlot,
            greaterThanOrEqualTo(1),
            reason: '$widthClass at width $width',
          );
        }
      }
    });

    test('the hanging threshold is exact', () {
      expect(_at(84, WidthClass.m).hanging, isTrue);
      expect(_at(83, WidthClass.m).hanging, isFalse);
    });

    test('runs in at the M split with the bar on the padding', () {
      final column = _at(62, WidthClass.m);
      expect(column.hanging, isFalse);
      expect(column.contentLeft, sidePaddingM + barInset);
      expect(column.measure, 52);
      expect(column.barColumn, sidePaddingM);
    });

    test('runs in at S with the bar on the padding', () {
      final column = _at(78, WidthClass.s);
      expect(column.hanging, isFalse);
      expect(column.measure, 70);
      expect(column.barColumn, sidePaddingS);
    });

    test('runs in at XS with the padding clear on both sides', () {
      final column = _at(46, WidthClass.xs);
      expect(column.hanging, isFalse);
      expect(column.measure, 40);
      expect(column.barColumn, sidePaddingXs);
      expect(46 - column.contentRight, sidePaddingXs);
    });

    test('keeps a run-in spinner off the edge past XS', () {
      for (final widthClass in [WidthClass.s, WidthClass.m]) {
        final column = _at(60, widthClass);
        expect(column.hanging, isFalse);
        expect(column.barColumn - spinnerSlot, greaterThanOrEqualTo(1));
      }
      expect(_at(46, WidthClass.xs).barColumn - spinnerSlot, 0);
    });

    test('shrinks below the measure floor in a tiny pane', () {
      expect(_at(18, WidthClass.xs).measure, 12);
    });

    test('never goes negative', () {
      expect(_at(3, WidthClass.xs).measure, 0);
    });
  });
}

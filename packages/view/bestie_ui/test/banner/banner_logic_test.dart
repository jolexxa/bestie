import 'dart:async';

import 'package:bestie_ui/bestie_ui.dart';
import 'package:fake_async/fake_async.dart';
import 'package:test/test.dart';

const _notification = BannerNotification(
  message: 'Saved',
  icon: '✓',
  duration: Duration(milliseconds: 500),
);

const _revealTick = Duration(milliseconds: 40);
const _slideTick = Duration(milliseconds: 30);

void main() {
  group('BannerLogic', () {
    test('unclips a row at a time, then holds at full height', () {
      fakeAsync((async) {
        final logic = BannerLogic(notification: _notification)..start();
        async.flushMicrotasks();
        expect(logic.value, isA<RevealingState>());
        expect(logic.value.notification, same(_notification));
        expect(logic.value.revealHeight, 0);

        for (var row = 1; row < bannerHeight; row++) {
          async.elapse(_revealTick);
          expect(logic.value.revealHeight, row);
        }
        async.elapse(_revealTick);
        expect(logic.value, isA<ShowingState>());
        expect(logic.value.revealHeight, bannerHeight);
        expect(logic.value.slideOffset, 0);
        logic.stop();
      });
    });

    test('holds for its duration before sliding out', () {
      fakeAsync((async) {
        final logic = BannerLogic(notification: _notification)..start();
        async.elapse(_revealTick * bannerHeight);
        expect(logic.value, isA<ShowingState>());

        async.elapse(_notification.duration - const Duration(milliseconds: 1));
        expect(logic.value, isA<ShowingState>());
        async.elapse(const Duration(milliseconds: 1));
        expect(logic.value, isA<HidingState>());
        logic.stop();
      });
    });

    test('slides right until it clears the edge, then completes once and '
        'takes no rows', () {
      fakeAsync((async) {
        final logic = BannerLogic(notification: _notification);
        var completions = 0;
        final binding = logic.bind()
          ..onOutput<BannerCompleted>((_) => completions++);
        logic.start();
        async.elapse(_revealTick * bannerHeight + _notification.duration);

        final offsets = <int>[];
        while (logic.value is HidingState) {
          offsets.add(logic.value.slideOffset);
          expect(logic.value.revealHeight, bannerHeight);
          async.elapse(_slideTick);
        }
        expect(offsets, hasLength(greaterThan(1)));
        expect(offsets.first, 0);
        expect(offsets, orderedEquals([...offsets]..sort()));
        expect(offsets.last, lessThan(bannerWidth + bannerSlideDistance));
        expect(logic.value, isA<DoneState>());
        expect(logic.value.revealHeight, 0);
        expect(completions, 1);

        async.elapse(const Duration(seconds: 5));
        expect(completions, 1);
        binding.dispose();
        logic.stop();
      });
    });

    test('announces every frame it changes', () {
      fakeAsync((async) {
        final logic = BannerLogic(notification: _notification);
        final heights = <int>[];
        final binding = logic.bind()
          ..onOutput<BannerUpdated>(
            (_) => heights.add(logic.value.revealHeight),
          );
        logic.start();
        async.elapse(_revealTick * bannerHeight);
        expect(heights, containsAllInOrder([0, 1, 2, bannerHeight]));
        binding.dispose();
        logic.stop();
      });
    });
  });

  group('BannerCubit', () {
    test('emits each frame and calls back once the banner is done', () {
      fakeAsync((async) {
        final cubit = BannerCubit(notification: _notification);
        var completed = 0;
        cubit.onCompleted = () => completed++;
        final heights = <int>[];
        final subscription = cubit.stream.listen(
          (state) => heights.add(state.revealHeight),
        );

        async.elapse(_revealTick * bannerHeight);
        expect(heights, contains(bannerHeight));
        expect(completed, 0);

        async.elapse(_notification.duration + const Duration(seconds: 1));
        expect(cubit.state.revealHeight, 0);
        expect(completed, 1);
        unawaited(subscription.cancel());
        unawaited(cubit.close());
        async.flushMicrotasks();
      });
    });
  });
}

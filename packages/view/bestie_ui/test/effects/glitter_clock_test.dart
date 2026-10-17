import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

/// Reports its tick on every frame.
class _Clocked extends StatefulComponent {
  const _Clocked({required this.onTick});

  final void Function(int tick) onTick;

  @override
  State<_Clocked> createState() => _ClockedState();
}

class _ClockedState extends State<_Clocked> with GlitterClock {
  @override
  Component build(BuildContext context) {
    component.onTick(tick);
    return const SizedBox();
  }
}

Component _host({required bool effects, required void Function(int) onTick}) =>
    ThemeEffects(
      enabled: effects,
      child: _Clocked(onTick: onTick),
    );

const _twoTicks = Duration(milliseconds: 200);

void main() {
  group('GlitterClock', () {
    test('holds still while theme effects are off', () async {
      await testNocterm('clock off', size: const Size(2, 1), (tester) async {
        final ticks = <int>[];
        await tester.pumpComponent(_host(effects: false, onTick: ticks.add));
        await Future<void>.delayed(_twoTicks);
        await tester.pump();

        expect(ticks, everyElement(1));
      });
    });

    test('advances on the overlay clock while effects are on', () async {
      await testNocterm('clock on', size: const Size(2, 1), (tester) async {
        final ticks = <int>[];
        await tester.pumpComponent(_host(effects: true, onTick: ticks.add));
        await Future<void>.delayed(_twoTicks);
        await tester.pump();
        expect(ticks.last, greaterThan(1));

        await tester.pumpComponent(_host(effects: false, onTick: ticks.add));
        final frozen = ticks.last;
        await Future<void>.delayed(_twoTicks);
        await tester.pump();
        expect(ticks.last, frozen);

        await tester.pumpComponent(const SizedBox());
      });
    });
  });

  group('ThemeEffects', () {
    test('defaults to on with no scope above', () async {
      await testNocterm('effects default', size: const Size(2, 1), (
        tester,
      ) async {
        bool? read;
        await tester.pumpComponent(
          Builder(
            builder: (context) {
              read = ThemeEffects.of(context);
              return const SizedBox();
            },
          ),
        );
        expect(read, isTrue);
      });
    });
  });
}

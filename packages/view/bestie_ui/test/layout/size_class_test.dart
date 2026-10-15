import 'package:bestie_ui/bestie_ui.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

/// Reports the size class its context resolves to.
class _Capture extends StatelessComponent {
  const _Capture({required this.onBuild});

  final void Function(SizeClass sizeClass) onBuild;

  @override
  Component build(BuildContext context) {
    onBuild(SizeClass.of(context));
    return const SizedBox();
  }
}

/// Rebuilds the provider above [child] on demand, keeping [child] the same
/// instance so only a notification could rebuild it.
class _Host extends StatefulComponent {
  const _Host({required this.child});

  final Component child;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  void rebuild() => setState(() {});

  @override
  Component build(BuildContext context) =>
      SizeClassProvider(child: component.child);
}

void main() {
  group('SizeClass', () {
    test('compares by value', () {
      expect(
        SizeClass.at(referenceS),
        const SizeClass(width: WidthClass.s, height: HeightClass.short),
      );
      expect(
        SizeClass.at(referenceS).hashCode,
        const SizeClass(
          width: WidthClass.s,
          height: HeightClass.short,
        ).hashCode,
      );
      expect(SizeClass.at(referenceS), isNot(SizeClass.at(referenceM)));
    });

    test('names its parts', () {
      expect(SizeClass.at(referenceM).toString(), 'SizeClass(m, regular)');
    });
  });

  group('SizeClassProvider', () {
    Future<SizeClass> provided(Size size) async {
      SizeClass? captured;
      await testNocterm('size class', size: size, (tester) async {
        await tester.pumpComponent(
          SizeClassProvider(
            child: _Capture(onBuild: (sizeClass) => captured = sizeClass),
          ),
        );
      });
      return captured!;
    }

    test('classifies the terminal it is given', () async {
      expect(await provided(referenceS), SizeClass.at(referenceS));
      expect(await provided(referenceM), SizeClass.at(referenceM));
      expect(await provided(referenceTiny), SizeClass.at(referenceTiny));
    });

    test('leaves dependents alone while the class holds', () async {
      var builds = 0;
      await testNocterm('rebuilds', size: referenceM, (tester) async {
        await tester.pumpComponent(
          _Host(child: _Capture(onBuild: (_) => builds++)),
        );
        tester.findState<_HostState>().rebuild();
        await tester.pump();
      });
      expect(builds, 1);
    });
  });
}

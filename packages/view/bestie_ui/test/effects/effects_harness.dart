import 'dart:math';

import 'package:bestie_ui/bestie_ui.dart';
import 'package:mocktail/mocktail.dart';
import 'package:nocterm/nocterm.dart';
import 'package:test/test.dart';

class MockRandom extends Mock implements Random {}

/// A generator that answers [double] for every draw and [pick] wrapped into
/// range for every whole-number draw.
MockRandom scriptedRandom({required double Function() double, int pick = 0}) {
  final random = MockRandom();
  when(random.nextDouble).thenAnswer((_) => double());
  when(() => random.nextInt(any())).thenAnswer(
    (invocation) => pick % (invocation.positionalArguments.first as int),
  );
  return random;
}

/// [child] under [theme], filling the screen.
Component themed(AppThemeData theme, Component child) => AppTheme(
  data: theme,
  child: TuiTheme(data: theme.tui, child: child),
);

/// Pumps a tick at a time until [done] holds, failing after [limit].
Future<void> pumpUntil(
  NoctermTester tester,
  bool Function() done, {
  Duration limit = const Duration(seconds: 4),
}) async {
  final watch = Stopwatch()..start();
  while (!done()) {
    if (watch.elapsed > limit) fail('timed out waiting');
    await tester.pump(overlayTickInterval);
  }
}

/// Pumps [count] frames a tick apart; each frame steps a field once.
Future<void> pumpTicks(NoctermTester tester, int count) async {
  for (var frame = 0; frame < count; frame++) {
    await tester.pump(overlayTickInterval);
  }
}

/// The theme a [ThemeDriver] shows, changed from the test.
class ThemeSwitch extends ChangeNotifier {
  ThemeSwitch(this.theme);

  AppThemeData theme;

  void show(AppThemeData next) {
    theme = next;
    notifyListeners();
  }
}

/// Rebuilds [child] in place under whatever theme [themes] holds.
class ThemeDriver extends StatefulComponent {
  const ThemeDriver({required this.themes, required this.child, super.key});

  final ThemeSwitch themes;
  final Component child;

  @override
  State<ThemeDriver> createState() => _ThemeDriverState();
}

class _ThemeDriverState extends State<ThemeDriver> {
  @override
  void initState() {
    super.initState();
    component.themes.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    component.themes.removeListener(_changed);
    super.dispose();
  }

  @override
  Component build(BuildContext context) =>
      themed(component.themes.theme, component.child);
}

/// Every drawn cell on screen, keyed by its column and row.
Map<String, Cell> drawnCells(NoctermTester tester, Size size) => {
  for (var y = 0; y < size.height; y++)
    for (var x = 0; x < size.width; x++)
      if (tester.terminalState.getCellAt(x, y) case final cell?
          when cell.char.trim().isNotEmpty)
        '$x,$y': cell,
};

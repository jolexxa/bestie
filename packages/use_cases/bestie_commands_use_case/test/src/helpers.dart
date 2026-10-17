import 'dart:async';

import 'package:bestie_commands_use_case/bestie_commands_use_case.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:mocktail/mocktail.dart';

class MockContribution extends Mock implements CommandContribution {}

class MockPane extends Mock implements Pane {}

Future<void> settle() => Future<void>.delayed(Duration.zero);

/// A use case over [commands] alone, started and opened.
CommandsUseCase sessionOf(List<Command> commands, {bool open = true}) {
  final contribution = MockContribution();
  when(() => contribution.commands).thenReturn(commands);
  final useCase = CommandsUseCase(contributions: [contribution]);
  if (open) useCase.open();
  return useCase;
}

/// A pane whose content and status the test drives through [content] and
/// [status], recording every query it was listed for in [queries].
final class PaneHarness {
  PaneHarness({
    String title = 'Demo',
    PaneFilter filter = PaneFilter.fuzzy,
    String? placeholder,
    String backLabel = 'Back',
  }) {
    when(() => pane.title).thenReturn(title);
    when(() => pane.filter).thenReturn(filter);
    when(() => pane.placeholder).thenReturn(placeholder);
    when(() => pane.backLabel).thenReturn(backLabel);
    when(() => pane.content(any())).thenAnswer((invocation) {
      queries.add(invocation.positionalArguments.single as String);
      return content.stream;
    });
    when(() => pane.status).thenAnswer((_) => status.stream);
  }

  final pane = MockPane();
  final content = StreamController<PaneContent>.broadcast();
  final status = StreamController<PaneStatus?>.broadcast();
  final List<String> queries = [];

  bool get watched => content.hasListener;
  bool get statusWatched => status.hasListener;

  Future<void> close() async {
    await content.close();
    await status.close();
  }
}

/// One section per list of rows, titled by position.
PaneContent listing(List<List<PaneRow>> sections) => PaneContent([
  for (var index = 0; index < sections.length; index++)
    PaneSection(title: 'Section $index', rows: sections[index]),
]);

CommandSessionPane paneOf(CommandsUseCase useCase) =>
    useCase.session as CommandSessionPane;

CommandSessionBrowsing browsingOf(CommandsUseCase useCase) =>
    useCase.session as CommandSessionBrowsing;

CommandSessionCollecting collectingOf(CommandsUseCase useCase) =>
    useCase.session as CommandSessionCollecting;

/// Builders for commands and pane actions in tests.
library;

import 'package:command_protocol/command_protocol.dart';

/// A command with sensible defaults: a flow with no params that ran, or
/// [pane] when given.
Command simpleCommand(
  String id, {
  String? title,
  String group = 'Test',
  String description = '',
  CommandTier tier = CommandTier.normal,
  String? glyph,
  String? shortcut,
  String keywords = '',
  String? running,
  Stream<Availability>? availability,
  Stream<CommandStatus?>? status,
  Future<CommandResult> Function(Answers answers)? invoke,
  Param? Function(Answers soFar)? next,
  Pane? pane,
}) => Command(
  id: id,
  title: title ?? id,
  description: description,
  tier: tier,
  glyph: glyph,
  shortcut: shortcut,
  keywords: keywords,
  group: group,
  availability: availability ?? const Stream.empty(),
  status: status ?? const Stream.empty(),
  body: pane == null
      ? CommandFlow(
          invoke: invoke ?? (_) async => const CommandRan(),
          next: next ?? CommandFlow.noParams,
          running: running,
        )
      : CommandPane(pane),
);

/// An action that records each run in [runs] and settles with [result].
PaneAction demoAction(
  List<String> runs,
  String name, {
  PaneKey key = const PrimaryKey(),
  PaneActionResult result = const PaneStay(),
  bool danger = false,
}) => PaneAction(
  key: key,
  label: name,
  danger: danger,
  invoke: () async {
    runs.add(name);
    return result;
  },
);

/// A subagent still at work when its parent's conversation is compacted.
final class RunningSubagent {
  const RunningSubagent({required this.name, this.headline});

  /// What other agents call it.
  final String name;

  /// One line on what it is up to, if it has said anything.
  final String? headline;
}

import 'package:dart_mappable/dart_mappable.dart';
import 'package:tool_protocol/src/models/exit_status.dart';

part 'contribution.mapper.dart';

/// Something a tool call produced besides its answer: kept with the call,
/// shown to the user, never sent to the model.
@MappableClass(discriminatorKey: 'type')
sealed class Contribution with ContributionMappable {
  const Contribution();

  String get type;
}

/// Where a stored body came from.
@MappableClass()
final class Source with SourceMappable {
  const Source({required this.url, this.title});

  final String url;
  final String? title;
}

/// The call's output path holds a text body; these are its measures.
@MappableClass()
sealed class RecordContribution extends Contribution
    with RecordContributionMappable {
  const RecordContribution({required this.lines, required this.chars});

  final int lines;
  final int chars;
}

/// The change a call made to the file at [path], kept as unified-diff text.
@MappableClass(discriminatorValue: 'diff')
final class DiffContribution extends RecordContribution
    with DiffContributionMappable {
  const DiffContribution({
    required this.path,
    required super.lines,
    required super.chars,
    required this.added,
    required this.removed,
  });

  final String path;

  /// Lines of the file the change put in.
  final int added;

  /// Lines of the file the change took out.
  final int removed;

  @override
  String get type => 'diff';
}

/// The file a call brought into being at [path], kept whole.
@MappableClass(discriminatorValue: 'created')
final class CreatedFileContribution extends RecordContribution
    with CreatedFileContributionMappable {
  const CreatedFileContribution({
    required this.path,
    required super.lines,
    required super.chars,
  });

  final String path;

  @override
  String get type => 'created';
}

/// The whole of what a call answered with, kept where the model saw only
/// the head of it.
@MappableClass(discriminatorValue: 'stored')
final class StoredOutputContribution extends RecordContribution
    with StoredOutputContributionMappable {
  const StoredOutputContribution({
    required this.summary,
    required super.lines,
    required super.chars,
    this.sources = const [],
  });

  /// The one line that stands for the body: a count of results, a title.
  final String summary;

  /// Where the body was drawn from, in the order it credits them.
  final List<Source> sources;

  @override
  String get type => 'stored';
}

/// How the process behind a call ended.
@MappableClass(discriminatorValue: 'exit')
final class ExitContribution extends Contribution
    with ExitContributionMappable {
  const ExitContribution({required this.status});

  final ExitStatus status;

  @override
  String get type => 'exit';
}

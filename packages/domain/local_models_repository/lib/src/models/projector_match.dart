import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/models/local_model.dart';
import 'package:local_models_repository/src/models/preferences.dart';

@model
sealed class ProjectorMatch {
  const ProjectorMatch(this.projector);
  final LocalProjector projector;
}

@model
final class BundledProjector extends ProjectorMatch {
  const BundledProjector(super.projector);
}

@model
final class MatchingCheckpoint extends ProjectorMatch {
  const MatchingCheckpoint(super.projector);
}

@model
final class UnverifiedProjector extends ProjectorMatch {
  const UnverifiedProjector(super.projector);
}

@model
final class IncompatibleProjector extends ProjectorMatch {
  const IncompatibleProjector(super.projector, this.reason);
  final String reason;
}

@model
final class ProjectorResolution {
  const ProjectorResolution({
    required this.selection,
    required this.matches,
    this.active,
  });
  final ProjectorSelection selection;
  final List<ProjectorMatch> matches;
  final LocalProjector? active;

  ProjectorMatch? match(String id) =>
      matches.where((m) => m.projector.id == id).firstOrNull;
}

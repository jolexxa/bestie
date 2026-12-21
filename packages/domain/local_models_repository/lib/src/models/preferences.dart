import 'package:intentions/intentions.dart';
import 'package:model_profiles/model_profiles.dart';

@model
sealed class ProjectorSelection {
  const ProjectorSelection();
}

@model
final class AutomaticProjector extends ProjectorSelection {
  const AutomaticProjector();
}

@model
final class DisabledProjector extends ProjectorSelection {
  const DisabledProjector();
}

@model
final class SelectedProjector extends ProjectorSelection {
  const SelectedProjector(this.id);
  final String id;
}

@model
final class LocalModelPreferences {
  const LocalModelPreferences({
    this.profile,
    this.projector = const AutomaticProjector(),
  });
  final ModelProfileId? profile;
  final ProjectorSelection projector;
}

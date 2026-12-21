import 'package:command_protocol/command_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/local_models_repository.dart';
import 'package:local_models_use_case/src/local_models_operations.dart';
import 'package:local_models_use_case/src/local_models_use_case.dart';
import 'package:local_server_protocol/local_server_protocol.dart';

@PartOf(LocalModelsUseCase)
class ProfilePickerPane extends Pane {
  ProfilePickerPane(this._operations, this.modelId);
  final LocalModelsOperations _operations;
  final String modelId;
  @override
  String get title => 'Prompt profile';

  @override
  Stream<PaneContent> content(String query) => _operations.library.map((
    library,
  ) {
    final model = library.modelById(modelId);
    if (model is! ValidModel || model.resolution is DetectedProfile) {
      return const PaneContent.empty();
    }
    return PaneContent([
      PaneSection(
        notes: const [
          PaneNote([
            PaneSpan(
              'Experimental. Loading or tool calls may fail.',
              PaneTone.warning,
            ),
          ]),
        ],
        rows: [
          for (final profile in [
            ...ModelProfileId.values,
            if (model.profile != null) null,
          ])
            PaneRow(
              id: profile?.name ?? 'clear',
              label: profile?.displayName ?? 'Clear manual selection',
              glyph: profile == model.profile ? '●' : '○',
              actions: [
                PaneAction.primary(
                  label: profile == null ? 'Clear' : 'Select',
                  invoke: () async => switch (await _operations.selectProfile(
                    modelId,
                    profile,
                  )) {
                    PreferenceChanged() => const PanePop(),
                    PreferenceRejected(:final reason) => PaneRejected(reason),
                  },
                ),
              ],
            ),
        ],
      ),
    ]);
  });
}

import 'dart:async';

import 'package:bestie_config_view/src/state/config_cubit.dart';
import 'package:bestie_config_view/src/state/provider_config_data.dart';
import 'package:bestie_config_view/src/state/provider_config_input.dart';
import 'package:bestie_config_view/src/state/provider_config_output.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:fireworks_use_case/fireworks_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:openrouter_use_case/openrouter_use_case.dart';
import 'package:provider_use_case/provider_use_case.dart';

@PartOf(ConfigCubit)
final class ProviderConfigLogic extends LogicBlock<ProviderConfigState> {
  ProviderConfigLogic({
    required ProviderUseCase providers,
    required ConfigUseCase config,
    required OpenRouterConfigKeys openRouter,
    required FireworksConfigKeys fireworks,
  }) {
    set(providers);
    set(config);
    set(openRouter);
    set(fireworks);
    set(ProviderConfigData()..snapshot = providers.providerConfig);
    set(ProviderRosterState());
    set(EndpointPresetState());
    set(ProviderDetailsState());
    set(EndpointTextEditingState());
    set(ProviderApiKeyEditingState());
    set(DiscardChangesState());
    set(DeleteEndpointState());
  }

  StreamSubscription<ProviderConfigSnapshot>? _providersSub;

  @override
  Transition getInitialState() => to<ProviderRosterState>();

  @override
  void onStart() {
    _providersSub = get<ProviderUseCase>().providerConfigStream.listen(
      (snapshot) => input(ProviderSnapshotChanged(snapshot)),
    );
  }

  @override
  void onStop() {
    unawaited(_providersSub?.cancel());
    _providersSub = null;
  }
}

@model
sealed class ProviderConfigState extends StateLogic<ProviderConfigState> {
  ProviderConfigState() {
    on<ProviderCommandRejected>((input) {
      data.actionError = input.message;
      return _updated();
    });
    on<ProviderSnapshotChanged>((input) {
      if (input.snapshot == data.snapshot) return toSelf();
      final selected = data.selectedId;
      data.snapshot = input.snapshot;
      if (selected != null && input.snapshot.entry(selected) == null) {
        data.openRoster();
        output(const ProviderConfigUpdated());
        return to<ProviderRosterState>();
      }
      if (this is ProviderRosterState) {
        data.selectedIndex = data.selectedIndex.clamp(
          0,
          data.rosterRowCount - 1,
        );
      }
      return _updated();
    });
  }

  ProviderConfigData get data => get<ProviderConfigData>();
  ProviderUseCase get providers => get<ProviderUseCase>();
  ConfigUseCase get config => get<ConfigUseCase>();
  ConfigAddressBase? get fixedAddress => switch (data.selectedEntry?.kind) {
    ProviderEditorKind.openRouter => get<OpenRouterConfigKeys>().apiKey.global,
    ProviderEditorKind.fireworks => get<FireworksConfigKeys>().apiKey.global,
    _ => null,
  };
  bool get editing => false;
  bool get dirty => data.dirty;

  Transition _updated() {
    output(const ProviderConfigUpdated());
    return toSelf();
  }

  Transition _leave(ProviderExitDestination destination) {
    if (data.dirty) {
      data.exitDestination = destination;
      data.selectedIndex = 0;
      output(const ProviderConfigUpdated());
      return to<DiscardChangesState>();
    }
    return _completeExit(destination);
  }

  Transition _completeExit(ProviderExitDestination destination) {
    switch (destination) {
      case ProviderRosterDestination():
        data.openRoster();
        output(ProviderExitCompleted(destination));
        output(const ProviderConfigUpdated());
        return to<ProviderRosterState>();
      case ProviderPageDestination() || ProviderOverlayDestination():
        output(ProviderExitCompleted(destination));
        return _formState();
      case ProviderCommandDestination():
        final entry = data.selectedEntry;
        if (entry != null) {
          output(ProviderCommandRequested(providerCommandRequest(entry)));
        }
        return _formState();
    }
  }

  Transition _formState() {
    if (data.selectedEntry?.kind == ProviderEditorKind.local) {
      return to<ProviderRosterState>();
    }
    if (data.selectedId == null && data.draft == null) {
      return to<ProviderRosterState>();
    }
    return to<ProviderDetailsState>();
  }

  Transition _activateEndpointAction() {
    switch (data.endpointActions[data.selectedIndex]) {
      case ProviderEndpointAction.baseUrl:
        input(const ProviderDraftEditRequested(ProviderDraftField.baseUrl));
      case ProviderEndpointAction.apiKey:
        input(const ProviderDraftEditRequested(ProviderDraftField.apiKey));
      case ProviderEndpointAction.save:
        return _save(const ProviderRosterDestination());
      case ProviderEndpointAction.chooseModel:
        return _leave(const ProviderCommandDestination());
      case ProviderEndpointAction.delete:
        return to<DeleteEndpointState>();
    }
    return toSelf();
  }

  Transition _save(ProviderExitDestination destination) {
    switch (providers.saveEndpoint(
      preset: data.preset!,
      draft: data.draft!,
      id: data.selectedId,
    )) {
      case EndpointSaved(:final id):
        data.selectedId = id;
        data.endpoint!.markSaved();
        return _completeExit(destination);
      case EndpointSaveRejected(:final message) ||
          EndpointSaveFailed(:final message):
        data.actionError = message;
        data.selectedIndex = data.endpointActions.indexOf(
          ProviderEndpointAction.save,
        );
        output(const ProviderConfigUpdated());
        return to<ProviderDetailsState>();
      case EndpointSaveMissing():
        data.openRoster();
        output(const ProviderConfigUpdated());
        return to<ProviderRosterState>();
    }
  }

  Transition _back() => _leave(const ProviderRosterDestination());
}

@model
final class ProviderRosterState extends ProviderConfigState {
  ProviderRosterState() {
    on<ProviderMoveSelection>((input) {
      data.selectedIndex = (data.selectedIndex + input.delta).clamp(
        0,
        data.rosterRowCount - 1,
      );
      output(ProviderCursorMoved(data.selectedIndex));
      return _updated();
    });
    on<ProviderActivate>((_) {
      if (data.selectedIndex == data.entries.length) {
        data.selectedIndex = 0;
        output(const ProviderConfigUpdated());
        return to<EndpointPresetState>();
      }
      final entry = data.entries[data.selectedIndex];
      if (entry.kind == ProviderEditorKind.local) {
        data.selectedId = entry.id;
        return _leave(const ProviderCommandDestination());
      }
      data.selectedId = entry.id;
      data.selectedIndex = 0;
      data.actionError = null;
      data.editingAddress = null;
      if (entry.kind == ProviderEditorKind.genericEndpoint) {
        if (!data.openExisting(entry, providers.endpointDraft(entry.id))) {
          return _back();
        }
      } else {
        data.endpoint = null;
      }
      output(const ProviderConfigUpdated());
      return to<ProviderDetailsState>();
    });
    on<ProviderBack>((_) => _leave(const ProviderOverlayDestination()));
    on<ProviderLeave>((input) => _leave(input.destination));
  }
}

@model
final class EndpointPresetState extends ProviderConfigState {
  EndpointPresetState() {
    on<ProviderMoveSelection>((input) {
      data.selectedIndex =
          (data.selectedIndex + input.delta) % openAiEndpointPresets.length;
      output(ProviderCursorMoved(data.selectedIndex));
      return _updated();
    });
    on<ProviderActivate>((_) {
      data.openPreset(openAiEndpointPresets[data.selectedIndex]);
      output(const ProviderConfigUpdated());
      return to<ProviderDetailsState>();
    });
    on<ProviderBack>((_) => _back());
    on<ProviderLeave>((input) => _leave(input.destination));
  }
}

@model
final class ProviderDetailsState extends ProviderConfigState {
  ProviderDetailsState() {
    on<ProviderMoveSelection>((input) {
      final max = data.draft == null ? 1 : data.endpointActions.length - 1;
      data.selectedIndex = (data.selectedIndex + input.delta).clamp(0, max);
      output(ProviderCursorMoved(data.selectedIndex));
      return _updated();
    });
    on<ProviderActivate>((_) {
      if (data.draft != null) return _activateEndpointAction();
      if (data.selectedIndex == 0) {
        data.editingAddress = fixedAddress;
        data.editError = null;
        config.beginEditing(data.editingAddress!);
        return to<ProviderApiKeyEditingState>();
      }
      return _leave(const ProviderCommandDestination());
    });
    on<ProviderDraftEditRequested>((input) {
      data.selectedIndex = input.field == ProviderDraftField.baseUrl ? 0 : 1;
      data.editError = null;
      return to<EndpointTextEditingState>();
    });
    on<ProviderBack>((_) => _back());
    on<ProviderLeave>((input) => _leave(input.destination));
  }
}

@model
final class ProviderApiKeyEditingState extends ProviderConfigState {
  ProviderApiKeyEditingState() {
    onExit(() {
      config.endEditing();
      data.editingAddress = null;
      data.editError = null;
    });
    onEnter(() {
      final address = data.editingAddress!;
      output(
        ProviderEditStarted(
          address.key.field.formatValue(config.resolveBase(address)),
        ),
      );
    });
    on<ProviderConfirmEdit>((input) {
      return switch (config.applyText(data.editingAddress!, input.text)) {
        ConfigTextApplied() => _finishEdit(),
        ConfigTextRejected(:final message) => _rejectEdit(message),
      };
    });
    on<ProviderCancelEdit>((_) => _finishEdit());
    on<ProviderBack>((_) => _finishEdit());
    on<ProviderLeave>((event) {
      input(event);
      return _finishEdit();
    });
  }

  @override
  bool get editing => true;

  Transition _finishEdit() {
    output(const ProviderConfigUpdated());
    return to<ProviderDetailsState>();
  }

  Transition _rejectEdit(String message) {
    data.editError = message;
    return _updated();
  }
}

@model
final class EndpointTextEditingState extends ProviderConfigState {
  EndpointTextEditingState() {
    onEnter(
      () => output(
        ProviderEditStarted(
          data.selectedIndex == 0 ? data.draft!.baseUrl : data.draft!.apiKey,
        ),
      ),
    );
    on<ProviderConfirmEdit>((input) {
      final field = data.selectedIndex == 0
          ? ProviderDraftField.baseUrl
          : ProviderDraftField.apiKey;
      final next = switch (field) {
        ProviderDraftField.baseUrl => data.draft!.copyWith(
          baseUrl: input.text,
        ),
        ProviderDraftField.apiKey => data.draft!.copyWith(apiKey: input.text),
      };
      if (field == ProviderDraftField.baseUrl &&
          input.text.trim().isNotEmpty &&
          absoluteEndpointUrl(input.text) == null) {
        return _rejectEdit('Must be an absolute URL with a host');
      }
      data.endpoint!.draft = next;
      return _finishEdit();
    });
    on<ProviderCancelEdit>((_) => _finishEdit());
    on<ProviderBack>((_) => _finishEdit());
    on<ProviderLeave>((event) {
      input(event);
      return _finishEdit();
    });
  }

  @override
  bool get editing => true;

  Transition _finishEdit() {
    data.editingAddress = null;
    data.editError = null;
    output(const ProviderConfigUpdated());
    return _formState();
  }

  Transition _rejectEdit(String message) {
    data.editError = message;
    return _updated();
  }
}

@model
final class DiscardChangesState extends ProviderConfigState {
  DiscardChangesState() {
    on<ProviderMoveSelection>((input) {
      data.selectedIndex = (data.selectedIndex + input.delta).clamp(0, 2);
      output(ProviderCursorMoved(data.selectedIndex));
      return _updated();
    });
    on<ProviderDiscardDecision>((input) {
      switch (input.decision) {
        case ProviderDiscardDecisionKind.keepEditing:
          data.selectedIndex = 0;
          output(const ProviderConfigUpdated());
          return _formState();
        case ProviderDiscardDecisionKind.discard:
          final destination = data.exitDestination;
          data.endpoint!.discard();
          return _completeExit(destination);
        case ProviderDiscardDecisionKind.save:
          return _save(data.exitDestination);
      }
    });
    on<ProviderActivate>((_) {
      final decision = ProviderDiscardDecisionKind.values[data.selectedIndex];
      input(ProviderDiscardDecision(decision));
      return toSelf();
    });
    on<ProviderBack>((_) {
      input(
        const ProviderDiscardDecision(ProviderDiscardDecisionKind.keepEditing),
      );
      return toSelf();
    });
    on<ProviderLeave>((_) => toSelf());
  }
}

@model
final class DeleteEndpointState extends ProviderConfigState {
  DeleteEndpointState() {
    on<ProviderDeleteDecision>((input) {
      if (!input.delete) {
        data.selectedIndex = data.endpointActions.indexOf(
          ProviderEndpointAction.delete,
        );
        output(const ProviderConfigUpdated());
        return _formState();
      }
      if (providers.deleteEndpoint(data.selectedId!) case EndpointDeleteFailed(
        :final message,
      )) {
        data.actionError = message;
        data.selectedIndex = data.endpointActions.indexOf(
          ProviderEndpointAction.delete,
        );
        output(const ProviderConfigUpdated());
        return _formState();
      }
      data.openRoster();
      output(const ProviderConfigUpdated());
      return to<ProviderRosterState>();
    });
    on<ProviderActivate>((_) {
      input(const ProviderDeleteDecision(delete: true));
      return toSelf();
    });
    on<ProviderBack>((_) {
      input(const ProviderDeleteDecision(delete: false));
      return toSelf();
    });
    on<ProviderLeave>((_) => toSelf());
  }

  bool get deletesSelectedModel =>
      data.snapshot.selectedProviderId == data.selectedId;
}

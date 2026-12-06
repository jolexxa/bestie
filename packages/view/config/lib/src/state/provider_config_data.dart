import 'package:config_protocol/config_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:provider_use_case/provider_use_case.dart';

@model
sealed class ProviderExitDestination {
  const ProviderExitDestination();
}

@model
final class ProviderRosterDestination extends ProviderExitDestination {
  const ProviderRosterDestination();
}

@model
final class ProviderPageDestination extends ProviderExitDestination {
  const ProviderPageDestination(this.delta);
  final int delta;
}

@model
final class ProviderOverlayDestination extends ProviderExitDestination {
  const ProviderOverlayDestination();
}

@model
final class ProviderCommandDestination extends ProviderExitDestination {
  const ProviderCommandDestination();
}

@model
enum ProviderEndpointAction {
  baseUrl('Endpoint URL', 'Absolute OpenAI-compatible base URL, including /v1'),
  apiKey(
    'API key (optional)',
    'Optional bearer token; leave blank for no authentication',
  ),
  save('Save endpoint', 'Validate and save URL and API key'),
  chooseModel('Choose model', 'Open this provider in Select model'),
  delete('Delete endpoint', 'Ask before removing this endpoint');

  const ProviderEndpointAction(this.label, this.description);
  final String label;
  final String description;
}

@model
final class ProviderEndpointEditor {
  ProviderEndpointEditor({
    required this.preset,
    required OpenAiEndpointDraft draft,
  }) : savedDraft = draft,
       draft = draft;

  final OpenAiEndpointPreset preset;
  OpenAiEndpointDraft savedDraft;
  OpenAiEndpointDraft draft;

  bool get dirty => draft != savedDraft;
  void discard() => draft = savedDraft;
  void markSaved() => savedDraft = draft;
}

@model
final class ProviderConfigData {
  ProviderConfigSnapshot snapshot = const ProviderConfigSnapshot([]);
  int selectedIndex = 0;
  String? selectedId;
  ProviderEndpointEditor? endpoint;

  OpenAiEndpointPreset? get preset => endpoint?.preset;
  OpenAiEndpointDraft? get draft => endpoint?.draft;
  ConfigAddressBase? editingAddress;
  String? editError;
  String? actionError;
  ProviderExitDestination exitDestination = const ProviderRosterDestination();

  bool get dirty => endpoint?.dirty ?? false;
  bool get adding => selectedId == null && draft != null;

  List<ProviderEndpointAction> get endpointActions => [
    ProviderEndpointAction.baseUrl,
    ProviderEndpointAction.apiKey,
    if (adding || dirty) ProviderEndpointAction.save,
    if (!adding) ...[
      ProviderEndpointAction.chooseModel,
      ProviderEndpointAction.delete,
    ],
  ];
  List<ProviderConfigEntry> get entries => snapshot.entries;

  ProviderConfigEntry? get selectedEntry {
    final id = selectedId;
    return id == null ? null : snapshot.entry(id);
  }

  int get rosterRowCount => entries.length + 1;

  void openRoster() {
    selectedId = null;
    endpoint = null;
    editingAddress = null;
    editError = null;
    actionError = null;
    selectedIndex = selectedIndex.clamp(0, rosterRowCount - 1);
  }

  void openPreset(OpenAiEndpointPreset value) {
    endpoint = ProviderEndpointEditor(preset: value, draft: value.draft);
    selectedId = null;
    selectedIndex = value.baseUrl == null ? 0 : 1;
    editError = null;
    actionError = null;
  }

  bool openExisting(ProviderConfigEntry entry, OpenAiEndpointDraft? value) {
    if (value == null) return false;
    endpoint = ProviderEndpointEditor(
      preset: OpenAiEndpointPreset.custom,
      draft: value,
    );
    selectedId = entry.id;
    selectedIndex = 0;
    editError = null;
    actionError = null;
    return true;
  }
}

import 'dart:async';

import 'package:bestie_config_view/src/state/config_cubit.dart';
import 'package:bestie_config_view/src/state/config_data.dart';
import 'package:bestie_config_view/src/state/config_input.dart';
import 'package:bestie_config_view/src/state/config_output.dart';
import 'package:bestie_config_view/src/state/provider_config_data.dart';
import 'package:bestie_config_view/src/state/provider_config_input.dart';
import 'package:bestie_config_view/src/state/provider_config_logic.dart';
import 'package:bestie_config_view/src/state/provider_config_output.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';

@PartOf(ConfigCubit)
final class ConfigLogic extends LogicBlock<ConfigState> {
  ConfigLogic({
    required ConfigUseCase configUseCase,
    required ConfigLayout layout,
    required ProviderConfigLogic providers,
  }) {
    set(configUseCase);
    set(layout);
    set(providers);
    set(ConfigData(selectedPageId: layout.initialPageId));
    set(BrowsingState());
    set(EditingState());
  }

  StreamSubscription<ConfigChange>? _configSub;
  LogicBlockBinding<ProviderConfigState>? _providerBinding;

  @override
  Transition getInitialState() => to<BrowsingState>();

  @override
  void onStart() {
    final providers = get<ProviderConfigLogic>();
    _providerBinding = providers.bind()
      ..onState<ProviderConfigState>(
        (_) => input(const ProviderEventOccurred(ProviderConfigUpdated())),
      )
      ..onOutput<ProviderConfigOutput>(
        (event) => input(ProviderEventOccurred(event)),
      );
    providers.start();
    _configSub = get<ConfigUseCase>().changes.listen(
      (_) => input(const ConfigChanged()),
    );
  }

  @override
  void onStop() {
    unawaited(_configSub?.cancel());
    _configSub = null;
    _providerBinding?.dispose();
    _providerBinding = null;
    get<ProviderConfigLogic>().stop();
  }
}

// ── States ────────────────────────────────────────────────

@model
@PartOf(ConfigCubit)
sealed class ConfigState extends StateLogic<ConfigState> {
  ConfigState() {
    on<Initialize>((input) {
      data.toolCount = input.toolCount;
      output(const ConfigStateUpdated());
      return toSelf();
    });
    on<OpenSession>((input) {
      _config.beginSession();
      data.toolCount = input.toolCount;
      output(const ConfigStateUpdated());
      return toSelf();
    });
    on<CloseSession>((_) {
      if (editing) _config.endEditing();
      if (providerState.editing) _providers.input(const ProviderCancelEdit());
      data.saveError = switch (_config.endSession()) {
        ConfigCommitFailed(:final message) => message,
        ConfigCommitted() => null,
      };
      output(const ConfigStateUpdated());
      data.editError = null;
      return to<BrowsingState>();
    });
    on<ProviderActivate>((event) {
      if (selectedPage is ConfigProvidersPage) _providers.input(event);
      return toSelf();
    });
    on<ProviderCommandRejected>((event) {
      if (selectedPage is ConfigProvidersPage) _providers.input(event);
      return toSelf();
    });
    on<ProviderEventOccurred>((input) {
      switch (input.event) {
        case ProviderEditStarted(:final text):
          output(ConfigEditStarted(text));
        case ProviderConfigUpdated():
          if (selectedPage is ConfigProvidersPage) {
            output(const ConfigStateUpdated());
          }
        case ProviderCursorMoved(:final index):
          if (selectedPage is ConfigProvidersPage) output(CursorMoved(index));
        case ProviderCommandRequested(:final request):
          output(ConfigCommandRequested(request));
        case ProviderExitCompleted(:final destination):
          switch (destination) {
            case ProviderPageDestination(:final delta):
              _changePage(delta);
            case ProviderOverlayDestination():
              output(const CloseRequested());
            case ProviderRosterDestination() || ProviderCommandDestination():
              break;
          }
      }
      return toSelf();
    });
    on<SelectRow>((input) {
      if (selectedPage is ConfigProvidersPage) {
        _providers.input(
          ProviderMoveSelection(input.index - providerState.data.selectedIndex),
        );
      } else {
        this.input(MoveSelection(input.index - selectedIndex));
      }
      return toSelf();
    });
  }

  ConfigData get data => get<ConfigData>();
  ConfigUseCase get _config => get<ConfigUseCase>();
  ConfigLayout get layout => get<ConfigLayout>();
  ProviderConfigLogic get _providers => get<ProviderConfigLogic>();
  ProviderConfigState get providerState => _providers.value;

  ConfigPage? get selectedPage => layout.pageById(data.selectedPageId);

  int get selectedIndex => data.selectedIndex;
  String? get editError => data.editError;

  /// Every address on the currently selected page, in order. Empty for
  /// custom pages (Info) and for unknown ids.
  List<ConfigAddressBase> get visibleAddresses => switch (selectedPage) {
    ConfigParamPage(:final addresses) => addresses.toList(),
    _ => const [],
  };

  ConfigAddressBase? get selectedAddress {
    final addresses = visibleAddresses;
    if (addresses.isEmpty) return null;
    return addresses[data.selectedIndex.clamp(0, addresses.length - 1)];
  }

  bool _hasUserValue(ConfigAddressBase address) =>
      _config.isExplicitBase(address);

  bool _applyAdjust(ConfigAddressBase address, int delta) {
    final current = _config.resolveBase(address);
    final next = address.key.field.adjustValue(current, delta);
    if (next == current) return false;
    _config.updateBase(address, ConfigEditBase.set(next));
    return true;
  }

  /// Whether the state is currently in text-editing mode.
  bool get editing => false;

  /// Max valid `selectedIndex` for the current page, or -1 when
  /// nothing on the page is selectable.
  int get selectionMax => switch (selectedPage) {
    ConfigParamPage(:final addresses) => addresses.length - 1,
    ConfigInfoPage(:final rowCount) => rowCount(data.toolCount) - 1,
    ConfigProvidersPage() => -1,
    ConfigDocumentPage() => -1,
    null => -1,
  };

  void _changePage(int delta) {
    final ids = layout.pages.map((p) => p.id).toList();
    final index = ids.indexOf(data.selectedPageId);
    final base = index == -1 ? 0 : index;
    data.selectedPageId = ids[(base + delta) % ids.length];
    data.selectedIndex = 0;
    output(const ConfigStateUpdated());
    output(const PageChanged());
  }
}

@model
final class BrowsingState extends ConfigState {
  BrowsingState() {
    on<MoveSelection>((input) {
      if (selectedPage is ConfigProvidersPage) {
        _providers.input(ProviderMoveSelection(input.delta));
        return toSelf();
      }
      final max = selectionMax;
      if (max < 0) return toSelf();
      final previous = data.selectedIndex;
      final next = (previous + input.delta).clamp(0, max);
      data.selectedIndex = next;
      output(const ConfigStateUpdated());
      if (next != previous) output(CursorMoved(next));
      return toSelf();
    });

    on<ChangePage>((input) {
      if (selectedPage is ConfigProvidersPage) {
        _providers.input(ProviderLeave(ProviderPageDestination(input.delta)));
      } else {
        _changePage(input.delta);
      }
      return toSelf();
    });

    on<ConfirmEdit>((input) {
      if (selectedPage is ConfigProvidersPage) {
        _providers.input(ProviderConfirmEdit(input.text));
      }
      return toSelf();
    });

    on<CancelEdit>((_) {
      if (selectedPage is ConfigProvidersPage) {
        _providers.input(const ProviderCancelEdit());
      }
      return toSelf();
    });

    on<InlineAdjust>((input) {
      final address = selectedAddress;
      if (address == null) return toSelf();
      if (!_applyAdjust(address, input.delta)) return toSelf();
      output(const ConfigStateUpdated());
      return toSelf();
    });

    on<BeginEdit>((input) {
      final address = selectedAddress;
      if (address == null) return toSelf();
      _config.beginEditing(address);
      return to<EditingState>();
    });

    on<ResetParam>((_) {
      final address = selectedAddress;
      if (address == null) return toSelf();
      if (!_hasUserValue(address)) return toSelf();
      _config.updateBase(address, const ConfigEditBase.clear());
      output(const ConfigStateUpdated());
      return toSelf();
    });

    on<RequestClose>((_) {
      if (selectedPage is ConfigProvidersPage) {
        _providers.input(const ProviderBack());
        return toSelf();
      }
      output(const CloseRequested());
      return toSelf();
    });

    on<ConfigChanged>((_) {
      data.selectedIndex = selectionMax < 0
          ? 0
          : data.selectedIndex.clamp(0, selectionMax);
      output(const ConfigStateUpdated());
      return toSelf();
    });
  }
}

@model
final class EditingState extends ConfigState {
  EditingState() {
    onEnter(() {
      final address = selectedAddress;
      if (address != null) {
        output(
          ConfigEditStarted(
            address.key.field.formatValue(_config.resolveBase(address)),
          ),
        );
      }
      output(const ConfigStateUpdated());
    });

    on<ConfirmEdit>((input) {
      final address = selectedAddress;
      if (address == null) return toSelf();
      switch (_config.applyText(address, input.text)) {
        case ConfigTextApplied():
          data.editError = null;
          return to<BrowsingState>();
        case ConfigTextRejected(:final message):
          data.editError = message;
          output(const ConfigStateUpdated());
          return toSelf();
      }
    });

    on<CancelEdit>((_) {
      _config.endEditing();
      data.editError = null;
      return to<BrowsingState>();
    });

    on<ChangePage>((input) {
      _config.endEditing();
      data.editError = null;
      _changePage(input.delta);
      return to<BrowsingState>();
    });

    on<RequestClose>((_) {
      _config.endEditing();
      data.editError = null;
      return to<BrowsingState>();
    });

    on<ConfigChanged>((_) {
      if (selectedAddress == null) {
        _config.endEditing();
        data.editError = null;
        data.selectedIndex = selectionMax < 0
            ? 0
            : data.selectedIndex.clamp(0, selectionMax);
        return to<BrowsingState>();
      }
      output(const ConfigStateUpdated());
      return toSelf();
    });
  }

  @override
  bool get editing => true;
}

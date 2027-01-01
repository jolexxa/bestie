import 'dart:async';

import 'package:bestie_config_view/src/state/collection_logic.dart';
import 'package:bestie_config_view/src/state/config_cubit.dart';
import 'package:bestie_config_view/src/state/config_data.dart';
import 'package:bestie_config_view/src/state/config_input.dart';
import 'package:bestie_config_view/src/state/config_output.dart';
import 'package:config_use_case/config_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:rxdart/rxdart.dart';
import 'package:tool_protocol/tool_protocol.dart';

@PartOf(ConfigCubit)
final class ConfigLogic extends LogicBlock<ConfigState> {
  ConfigLogic({
    required ConfigUseCase configUseCase,
    required ConfigLayout layout,
    required ValueStream<ToolDefinitions> availableTools,
    required Map<String, ConfigCollectionEditor> editors,
  }) : _availableTools = availableTools {
    set(configUseCase);
    set(layout);
    set(<String, CollectionLogic>{
      for (final page in layout.pages.whereType<ConfigParamPage>())
        for (final section
            in page.sections.whereType<ConfigCollectionSection>())
          section.id: CollectionLogic(
            section: section,
            editor: editors[section.id]!,
            config: configUseCase,
          ),
    });
    set(
      ConfigData(
        selectedPageId: layout.initialPageId,
        tools: availableTools.value.definitions,
      ),
    );
    set(BrowsingState());
    set(EditingState());
  }

  final ValueStream<ToolDefinitions> _availableTools;
  StreamSubscription<ToolDefinitions>? _toolsSub;
  StreamSubscription<ConfigChange>? _configSub;
  final _bindings = <LogicBlockBinding<CollectionState>>[];

  @override
  Transition getInitialState() => to<BrowsingState>();

  @override
  void onStart() {
    for (final entry in get<Map<String, CollectionLogic>>().entries) {
      final child = entry.value;
      bool active() =>
          get<ConfigData>().activeId(get<ConfigLayout>()) == entry.key;
      final binding = child.bind()
        ..onState<CollectionState>((state) {
          if (active()) {
            input(const CollectionEventOccurred(ConfigStateUpdated()));
            input(
              CollectionEventOccurred(CursorMoved(state.data.selectedIndex)),
            );
          }
        })
        ..onOutput<ConfigOutput>((event) {
          if (active()) input(CollectionEventOccurred(event));
        })
        ..onOutput<ChangePage>(
          (event) => input(CollectionPageRequested(event.delta)),
        )
        ..onOutput<CollectionBack>((_) => input(const CollectionBack()));
      _bindings.add(binding);
      child.start();
    }
    _toolsSub = _availableTools.listen(
      (tools) => input(ToolsChanged(tools.definitions)),
    );
    _configSub = get<ConfigUseCase>().changes.listen(
      (_) => input(const ConfigChanged()),
    );
  }

  @override
  void onStop() {
    unawaited(_toolsSub?.cancel());
    _toolsSub = null;
    unawaited(_configSub?.cancel());
    _configSub = null;
    for (final binding in _bindings) {
      binding.dispose();
    }
    _bindings.clear();
    for (final child in get<Map<String, CollectionLogic>>().values) {
      child.stop();
    }
  }
}

extension on ConfigData {
  String? activeId(ConfigLayout layout) {
    if (openedCollection != null) return openedCollection;
    return switch (layout.pageById(selectedPageId)) {
      ConfigParamPage(sections: [ConfigCollectionSection(:final id)]) => id,
      _ => null,
    };
  }
}

@model
final class ConfigMenuRow {
  const ConfigMenuRow.field(this.address) : collection = null;
  const ConfigMenuRow.collection(this.collection) : address = null;
  final ConfigAddressBase? address;
  final ConfigCollectionSection? collection;
}

// ── States ────────────────────────────────────────────────

@model
@PartOf(ConfigCubit)
sealed class ConfigState extends StateLogic<ConfigState> {
  ConfigState() {
    on<ToolsChanged>((input) {
      if (identical(data.tools, input.tools)) return toSelf();
      data.tools = input.tools;
      if (selectedPage is ConfigInfoPage) {
        final previous = data.selectedIndex;
        _clampSelection();
        output(const ConfigStateUpdated());
        if (data.selectedIndex != previous) {
          output(CursorMoved(data.selectedIndex));
        }
      }
      return toSelf();
    });
    on<OpenSession>((_) {
      _config.beginSession();
      output(const ConfigStateUpdated());
      return toSelf();
    });
    on<CloseSession>((_) {
      if (editing) _config.endEditing();
      if (collectionState?.editing ?? false) {
        _collection?.input(const CancelEdit());
      }
      data.saveError = switch (_config.endSession()) {
        ConfigCommitFailed(:final message) => message,
        ConfigCommitted() => null,
      };
      output(const ConfigStateUpdated());
      data.editError = null;
      return to<BrowsingState>();
    });
    on<CollectionActivate>((event) {
      if (_collection case final child?) {
        child.input(event);
      } else if (selectedCollection case final section?) {
        data.openedCollection = section.id;
        output(const ConfigStateUpdated());
        output(const PageChanged());
      }
      return toSelf();
    });
    on<CollectionBack>((_) {
      if (data.openedCollection != null) {
        data.openedCollection = null;
        output(const ConfigStateUpdated());
        output(CursorMoved(data.selectedIndex));
      } else {
        output(const CloseRequested());
      }
      return toSelf();
    });
    on<CollectionCommandRejected>((event) {
      _collection?.input(event);
      return toSelf();
    });
    on<CollectionEventOccurred>((event) {
      output(event.event);
      return toSelf();
    });
    on<CollectionPageRequested>((event) {
      _changePage(event.delta);
      return toSelf();
    });
    on<SelectRow>((event) {
      _collection?.input(event);
      return toSelf();
    });
  }

  ConfigData get data => get<ConfigData>();
  ConfigUseCase get _config => get<ConfigUseCase>();
  ConfigLayout get layout => get<ConfigLayout>();
  CollectionLogic? get _collection =>
      get<Map<String, CollectionLogic>>()[data.activeId(layout)];
  CollectionState? get collectionState => _collection?.value;

  ConfigPage? get selectedPage => layout.pageById(data.selectedPageId);

  int get selectedIndex => data.selectedIndex;
  String? get editError => data.editError;

  List<ConfigMenuRow> get menuRows => [
    if (selectedPage case ConfigParamPage(:final sections))
      for (final section in sections)
        if (section is ConfigCollectionSection)
          ConfigMenuRow.collection(section)
        else
          for (final address in section.addresses) ConfigMenuRow.field(address),
  ];

  ConfigMenuRow? get _selectedRow =>
      _collection == null ? menuRows.elementAtOrNull(data.selectedIndex) : null;
  ConfigAddressBase? get selectedAddress => _selectedRow?.address;
  ConfigCollectionSection? get selectedCollection => _selectedRow?.collection;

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
    ConfigParamPage() => menuRows.length - 1,
    ConfigInfoPage(:final rowCount) => rowCount(data.tools.length) - 1,
    ConfigDocumentPage() => -1,
    null => -1,
  };

  void _clampSelection() {
    final max = selectionMax;
    data.selectedIndex = max < 0 ? 0 : data.selectedIndex.clamp(0, max);
  }

  void _changePage(int delta) {
    final ids = layout.pages.map((p) => p.id).toList();
    final index = ids.indexOf(data.selectedPageId);
    final base = index == -1 ? 0 : index;
    data.openedCollection = null;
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
      if (_collection case final child?) {
        child.input(input);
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
      if (_collection case final child?) {
        child.input(input);
      } else {
        _changePage(input.delta);
      }
      return toSelf();
    });

    on<ConfirmEdit>((event) {
      _collection?.input(event);
      return toSelf();
    });

    on<CancelEdit>((event) {
      _collection?.input(event);
      return toSelf();
    });

    on<InlineAdjust>((input) {
      if (_collection case final child?) {
        child.input(input);
        return toSelf();
      }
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
      if (_collection case final child?) {
        child.input(const RequestClose());
        return toSelf();
      }
      output(const CloseRequested());
      return toSelf();
    });

    on<ConfigChanged>((_) {
      _clampSelection();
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
        _clampSelection();
        return to<BrowsingState>();
      }
      output(const ConfigStateUpdated());
      return toSelf();
    });
  }

  @override
  bool get editing => true;
}

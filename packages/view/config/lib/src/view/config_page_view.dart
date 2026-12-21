import 'dart:async';

import 'package:best_text/best_text.dart';
import 'package:bestie_config_view/bestie_config_view.dart';
import 'package:bestie_config_view/src/view/components/credits_section.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/legacy.dart';
import 'package:blocterm/blocterm.dart';
import 'package:config_repository/config_repository.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:provider_use_case/provider_use_case.dart';

/// Full-screen config overlay with two-pane layout.
///
/// Reads its [ConfigCubit] from an ancestral [BlocProvider] mounted by
/// the router (see `Router` in `app/router/router_component.dart`). The cubit
/// outlives this view across open/close toggles, so `selectedPageId`
/// and friends survive a `Ctrl+O` round-trip.
@view
class ConfigPageView extends StatefulComponent {
  const ConfigPageView({super.key});

  /// The page's name in the top bar's pill.
  static const String title = 'Config';

  @override
  State<ConfigPageView> createState() => _ConfigPageViewState();
}

class _ConfigPageViewState extends State<ConfigPageView> {
  late final ConfigCubit _cubit;
  late final StreamSubscription<ConfigEditStarted> _editSubscription;
  final ScrollController _listController = ScrollController();
  final EditorController _editController = EditorController();

  @override
  void initState() {
    super.initState();
    _cubit = BlocProvider.of<ConfigCubit>(context, listen: false)
      ..onCursorMoved = _onCursorMoved
      ..onPageChanged = _onPageChanged;
    _editSubscription = _cubit.outputsOf<ConfigEditStarted>().listen((event) {
      _editController.text = event.text;
      _editController.selection = Selection.cursor(event.text.length);
    });
  }

  @override
  void dispose() {
    _cubit
      ..onCursorMoved = null
      ..onPageChanged = null;
    unawaited(_editSubscription.cancel());
    _listController.dispose();
    _editController.dispose();
    super.dispose();
  }

  /// Keeps the freshly-selected row visible after a nav input.
  void _onCursorMoved(int index) {
    _listController.ensureIndexVisible(index: _visualIndex(index));
  }

  /// Resets the viewport to the top after switching pages.
  void _onPageChanged() {
    _listController.jumpTo(0);
  }

  /// Maps a logical row index to its visual row index, accounting for
  /// inline section headings on multi-section pages and the info page's
  /// custom layout.
  int _visualIndex(int paramIdx) {
    final state = _cubit.state;
    final page = state.selectedPage;
    if (page is ConfigInfoPage) {
      return page.visualIndex(paramIdx, state.data.toolCount);
    }
    if (page is ConfigProvidersPage) return paramIdx + 1;
    if (page is ConfigParamPage && page.sections.length > 1) {
      return _visualIndexFor(page, paramIdx);
    }
    return paramIdx;
  }

  /// Moves the selection to row [index].
  void _selectRow(int index) {
    final current = _cubit.state.selectedIndex;
    if (index != current) _cubit.moveSelection(index - current);
  }

  /// Double-click: select the row, then begin editing if it's editable.
  void _activateRow(int index, ConfigAddressBase address) {
    _selectRow(index);
    if (address.key.field.customEditable) _cubit.beginEdit();
  }

  /// Click a section tab: change to that page (mouse equivalent of Tab).
  void _selectPage(List<ConfigPage> pages, int index) {
    final current = pages.indexWhere(
      (p) => p.id == _cubit.state.data.selectedPageId,
    );
    if (index != current && current != -1) _cubit.changePage(index - current);
  }

  /// Inserts a line break at the cursor, for terminals that never deliver
  /// a modified Enter.
  void _insertNewline() {
    final text = _editController.text;
    final selection = _editController.selection;
    final start = selection.main.start.clamp(0, text.length);
    final end = selection.main.end.clamp(0, text.length);
    _editController.text =
        '${text.substring(0, start)}\n${text.substring(end)}';
    _editController.selection = Selection.cursor(start + 1);
  }

  // ── Keyboard ────────────────────────────────────────────

  /// Base config-page actions (always present when not editing a value).
  List<KeyAction> _buildBaseActions(
    ConfigState state,
    AppThemeData appTheme,
  ) {
    final page = state.selectedPage;
    final editable = page is ConfigParamPage;
    final providers = page is ConfigProvidersPage;
    final scrollOnly = page is ConfigDocumentPage;

    return [
      KeyAction(
        label: scrollOnly ? 'Scroll' : 'Nav',
        key: LogicalKey.arrowUp,
        onActivate: scrollOnly
            ? () => _listController.scrollUp(3)
            : () => _cubit.moveSelection(-1),
      ),
      KeyAction(
        label: scrollOnly ? 'Scroll' : 'Nav',
        key: LogicalKey.arrowDown,
        visible: false,
        onActivate: scrollOnly
            ? () => _listController.scrollDown(3)
            : () => _cubit.moveSelection(1),
      ),
      if ((editable || providers) && !state.editing) ...[
        if (state.selectedAddress != null) ...[
          KeyAction(
            label: 'Adjust',
            key: LogicalKey.arrowLeft,
            onActivate: () => _cubit.adjustValue(-1),
          ),
          KeyAction(
            label: 'Adjust',
            key: LogicalKey.arrowRight,
            visible: false,
            onActivate: () => _cubit.adjustValue(1),
          ),
          if (state.selectedAddress?.key.field.customEditable ?? false)
            KeyAction(
              label: 'Edit',
              key: LogicalKey.enter,
              onActivate: _cubit.beginEdit,
            ),
          KeyAction(
            label: 'Reset',
            key: LogicalKey.keyR,
            onActivate: _cubit.resetParam,
          ),
        ],
        if (providers)
          KeyAction(
            label: 'Open',
            key: LogicalKey.enter,
            onActivate: _cubit.activateProvider,
          ),
      ],
      KeyAction(
        label: configPagesHint.label,
        key: LogicalKey.tab,
        onActivate: () => _cubit.changePage(1),
      ),
      KeyAction(
        label: 'Prev page',
        key: LogicalKey.tab,
        shift: true,
        visible: false,
        onActivate: () => _cubit.changePage(-1),
      ),
      KeyAction(
        label: configCloseHint.label,
        key: LogicalKey.escape,
        onActivate: _cubit.requestClose,
      ),
    ];
  }

  /// Editing-mode actions, contributed as a nested [InputActions] scope so
  /// `Esc=Cancel` shadows the base `Esc=Close` while editing. Submit is
  /// handled by the [Editor]'s own `onSubmitted`, not a [KeyAction].
  /// Returns `null` when not in edit mode.
  List<KeyAction>? _buildEditingActions(ConfigState state) {
    if (!state.editing && !state.providerState.editing) return null;
    return [
      KeyAction(
        label: configNewlineHint.label,
        key: LogicalKey.keyN,
        ctrl: true,
        onActivate: _insertNewline,
      ),
      KeyAction(
        label: configCancelHint.label,
        key: LogicalKey.escape,
        onActivate: _cubit.cancelEdit,
      ),
    ];
  }

  // ── Build ───────────────────────────────────────────────

  @override
  Component build(BuildContext context) {
    final theme = TuiTheme.of(context);

    return BlocBuilder<ConfigCubit, ConfigState>(
      builder: (context, state) {
        final appTheme = AppTheme.of(context);
        final baseActions = _buildBaseActions(state, appTheme);
        final editingActions = _buildEditingActions(state);
        final resolver = _cubit.resolver;

        final sidePadding = SizeClass.of(context).width.sidePadding;

        Component pageContent(BuildContext ctx) => Focusable(
          focused: true,
          onKeyEvent: (event) => InputActions.dispatch(ctx, event),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TopBar(
                content: const PageContent(ConfigPageView.title),
                onConfig: _cubit.requestClose,
              ),
              if (state.data.saveError case final message?)
                Text(message, style: TextStyle(color: theme.error)),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: sidePadding.toDouble(),
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 12,
                        child: SectionTabs(
                          pages: state.layout.pages,
                          selectedPageId: state.data.selectedPageId,
                          onSelectPage: (index) =>
                              _selectPage(state.layout.pages, index),
                        ),
                      ),
                      SizedBox(
                        width: 1,
                        child: Container(color: theme.outlineVariant),
                      ),
                      Expanded(
                        child: _buildPage(state, appTheme, resolver),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );

        return Container(
          color: theme.background,
          child: InputActions(
            actions: baseActions,
            child: editingActions == null
                ? Builder(builder: pageContent)
                : InputActions(
                    actions: editingActions,
                    child: Builder(builder: pageContent),
                  ),
          ),
        );
      },
    );
  }

  /// Builds the right-pane content for the selected page.
  Component _buildPage(
    ConfigState state,
    AppThemeData appTheme,
    ConfigView resolver,
  ) {
    final page = state.selectedPage;
    return switch (page) {
      final ConfigParamPage p when p.sections.length > 1 => _buildSectionedPage(
        state: state,
        appTheme: appTheme,
        resolver: resolver,
        sections: p.sections,
        header: PageHeader(title: p.label),
      ),
      final ConfigParamPage p => _buildParamListPage(
        title: p.label,
        state: state,
        appTheme: appTheme,
        resolver: resolver,
      ),
      ConfigProvidersPage(:final label) => _buildProvidersPage(
        title: label,
        state: state,
        resolver: resolver,
      ),
      ConfigInfoPage(:final label) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(title: label),
          Expanded(
            child: InfoSection(
              selectedIndex: state.selectedIndex,
              controller: _listController,
              onSelect: _selectRow,
            ),
          ),
        ],
      ),
      ConfigDocumentPage(:final id, :final label) when id == 'credits' =>
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PageHeader(title: label),
            Expanded(child: CreditsSection(controller: _listController)),
          ],
        ),
      ConfigDocumentPage(:final id) => throw StateError(
        'No document renderer for config page "$id"',
      ),
      null => const SizedBox(),
    };
  }

  Component _buildProvidersPage({
    required String title,
    required ConfigState state,
    required ConfigView resolver,
  }) {
    final provider = state.providerState;
    final data = provider.data;
    final rows = <Component>[];

    void action(int index, String label, String subtitle) {
      rows.add(
        Hoverable(
          onTap: () => _cubit.selectProviderRow(index),
          onActivate: () => _cubit
            ..selectProviderRow(index)
            ..activateProvider(),
          builder: (context, {required hovered}) => ProviderRow(
            title: label,
            subtitle: subtitle,
            isSelected: index == data.selectedIndex,
            hovered: hovered,
          ),
        ),
      );
    }

    void errorText() {
      if (data.actionError == null) return;
      rows.add(
        Padding(
          padding: const EdgeInsets.all(2),
          child: Text(
            '⚠ ${data.actionError}',
            style: TextStyle(color: AppTheme.of(context).error),
          ),
        ),
      );
    }

    switch (provider) {
      case ProviderRosterState():
        for (var index = 0; index < data.entries.length; index++) {
          final entry = data.entries[index];
          action(
            index,
            entry.displayName,
            entry.kind == ProviderEditorKind.genericEndpoint
                ? '${entry.statusLabel} · ${entry.baseUrl ?? 'No URL'}'
                : entry.statusLabel,
          );
        }
        action(
          data.entries.length,
          '+ Add OpenAI-compatible endpoint',
          'URL and optional API key',
        );
      case EndpointPresetState():
        for (var index = 0; index < openAiEndpointPresets.length; index++) {
          final preset = openAiEndpointPresets[index];
          action(
            index,
            preset.displayName,
            preset.baseUrl ?? 'Custom OpenAI-compatible server',
          );
        }
      case ProviderDetailsState():
        if (data.endpoint != null) {
          _addProviderDraftRows(
            rows: rows,
            provider: provider,
          );
        } else {
          final address = provider.fixedAddress!;
          rows.add(
            Hoverable(
              onTap: () => _cubit.selectProviderRow(0),
              onActivate: () => _cubit
                ..selectProviderRow(0)
                ..activateProvider(),
              builder: (context, {required hovered}) => ConfigRow(
                address: address,
                resolver: resolver,
                isSelected: data.selectedIndex == 0,
                isEditing: false,
                hovered: hovered,
              ),
            ),
          );
          action(1, 'Choose model', 'Open this provider in Select model');
        }
      case ProviderApiKeyEditingState():
        if (data.editingAddress case final address?) {
          rows.add(
            ConfigRow(
              address: address,
              resolver: resolver,
              isSelected: true,
              isEditing: true,
              editController: _editController,
              editError: data.editError,
              onConfirm: _cubit.confirmEdit,
            ),
          );
        }
      case EndpointTextEditingState():
        _addProviderDraftRows(
          rows: rows,
          provider: provider,
        );
      case DiscardChangesState():
        action(0, 'Save and leave', 'Validate and save this endpoint');
        action(1, 'Discard changes', 'Abandon this draft');
        action(2, 'Keep editing', 'Return to this endpoint');
      case DeleteEndpointState():
        action(
          0,
          'Delete ${data.selectedEntry?.displayName ?? 'endpoint'}',
          provider.deletesSelectedModel
              ? 'Chat will stop until another model is selected'
              : 'Enter confirms · Esc cancels',
        );
    }
    errorText();

    final detailName =
        data.selectedEntry?.displayName ??
        data.preset?.displayName ??
        'Endpoint';
    final heading = switch (provider) {
      ProviderRosterState() => title,
      EndpointPresetState() => '‹ Add OpenAI-compatible endpoint',
      DiscardChangesState() => '‹ Unsaved endpoint changes',
      DeleteEndpointState() => '‹ Confirm deletion',
      _ => '‹ $detailName',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(title: heading),
        Expanded(
          child: ScrollableListShell(
            controller: _listController,
            itemCount: rows.length,
            itemBuilder: (_, index) => rows[index],
          ),
        ),
      ],
    );
  }

  void _addProviderDraftRows({
    required List<Component> rows,
    required ProviderConfigState provider,
  }) {
    final data = provider.data;
    final draft = data.draft!;
    final editing = provider is EndpointTextEditingState;
    for (var index = 0; index < 2; index++) {
      rows.add(
        Hoverable(
          onTap: () => _cubit.selectProviderRow(index),
          onActivate: () => _cubit
            ..selectProviderRow(index)
            ..activateProvider(),
          builder: (context, {required hovered}) => ProviderFieldRow(
            label: data.endpointActions[index].label,
            description: data.endpointActions[index].description,
            value: index == 0 ? draft.baseUrl : draft.apiKey,
            secret: index == 1,
            selected: data.selectedIndex == index,
            editing: editing && data.selectedIndex == index,
            hovered: hovered,
            controller: editing && data.selectedIndex == index
                ? _editController
                : null,
            error: editing && data.selectedIndex == index
                ? data.editError
                : null,
            onConfirm: _cubit.confirmEdit,
          ),
        ),
      );
    }
    for (var index = 2; index < data.endpointActions.length; index++) {
      final action = data.endpointActions[index];
      rows.add(
        Hoverable(
          onTap: () => _cubit.selectProviderRow(index),
          onActivate: () => _cubit
            ..selectProviderRow(index)
            ..activateProvider(),
          builder: (context, {required hovered}) => ProviderRow(
            title: action.label,
            subtitle: action.description,
            isSelected: data.selectedIndex == index,
            hovered: hovered,
          ),
        ),
      );
    }
  }

  /// Single-section editable page: page title + flat scrollable row list.
  Component _buildParamListPage({
    required String title,
    required ConfigState state,
    required AppThemeData appTheme,
    required ConfigView resolver,
  }) {
    final addresses = state.visibleAddresses;
    final header = PageHeader(title: title);

    if (addresses.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: Center(
              child: Text(
                'No parameters.',
                style: TextStyle(color: appTheme.muted),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(
          child: ScrollableListShell(
            controller: _listController,
            itemCount: addresses.length,
            itemBuilder: (_, i) {
              final isSelected = i == state.selectedIndex;
              final isEditing = state.editing && isSelected;
              return Hoverable(
                onTap: () => _selectRow(i),
                onActivate: () => _activateRow(i, addresses[i]),
                builder: (context, {required hovered}) => ConfigRow(
                  address: addresses[i],
                  resolver: resolver,
                  isSelected: isSelected,
                  isEditing: isEditing,
                  hovered: hovered,
                  editController: isEditing ? _editController : null,
                  editError: isEditing ? state.editError : null,
                  onConfirm: isEditing ? _cubit.confirmEdit : null,
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  /// Multi-section editable page: page title + flat scrollable row list
  /// with inline section headings.
  Component _buildSectionedPage({
    required ConfigState state,
    required AppThemeData appTheme,
    required ConfigView resolver,
    required List<ConfigSection> sections,
    required PageHeader header,
  }) {
    if (state.visibleAddresses.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: Center(
              child: Text(
                'No parameters.',
                style: TextStyle(color: appTheme.muted),
              ),
            ),
          ),
        ],
      );
    }

    final visual = <Component>[];
    var paramIdx = 0;
    for (var s = 0; s < sections.length; s++) {
      final section = sections[s];
      visual.add(
        SectionHeading(
          label: section.heading,
          suppressTopSpacer: s == 0,
        ),
      );
      for (final address in section.addresses) {
        final index = paramIdx;
        final isSelected = index == state.selectedIndex;
        final isEditing = state.editing && isSelected;
        visual.add(
          Hoverable(
            onTap: () => _selectRow(index),
            onActivate: () => _activateRow(index, address),
            builder: (context, {required hovered}) => ConfigRow(
              address: address,
              resolver: resolver,
              isSelected: isSelected,
              isEditing: isEditing,
              hovered: hovered,
              editController: isEditing ? _editController : null,
              editError: isEditing ? state.editError : null,
              onConfirm: isEditing ? _cubit.confirmEdit : null,
            ),
          ),
        );
        paramIdx++;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(
          child: ScrollableListShell(
            controller: _listController,
            itemCount: visual.length,
            itemBuilder: (_, i) => visual[i],
          ),
        ),
      ],
    );
  }
}

/// [paramIdx] past the heading of its own section and of every section
/// before it.
int _visualIndexFor(ConfigParamPage page, int paramIdx) {
  var headings = 0;
  var remaining = paramIdx;
  for (final section in page.sections) {
    headings++;
    if (remaining < section.addresses.length) break;
    remaining -= section.addresses.length;
  }
  return paramIdx + headings;
}

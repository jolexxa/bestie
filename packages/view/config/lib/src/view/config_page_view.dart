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
      return page.visualIndex(paramIdx, state.data.tools.length);
    }
    if (state.collectionState != null) return paramIdx;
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
    final collection = state.collectionState;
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
      if (editable && !state.editing) ...[
        if (collection?.selected case CollectionField(
          :final key,
        ) when !key.field.customEditable) ...[
          KeyAction(
            label: 'Adjust',
            key: LogicalKey.arrowLeft,
            onActivate: () => _cubit.adjustValue(-1),
          ),
          KeyAction(
            label: 'Adjust',
            key: LogicalKey.arrowRight,
            onActivate: () => _cubit.adjustValue(1),
          ),
        ],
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
        if (collection != null || state.selectedCollection != null)
          KeyAction(
            label: collection?.selected is CollectionField ? 'Edit' : 'Open',
            key: LogicalKey.enter,
            onActivate: _cubit.activateCollection,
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
    if (!state.editing && !(state.collectionState?.editing ?? false)) {
      return null;
    }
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
    if (state.collectionState case final collection?) {
      return _buildCollection(collection, resolver);
    }
    return switch (page) {
      final ConfigParamPage p => _buildSettings(p, state, appTheme, resolver),
      ConfigInfoPage(:final label) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(title: label),
          Expanded(
            child: InfoSection(
              tools: state.data.tools,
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

  Component _buildCollection(CollectionState state, ConfigView resolver) {
    final data = state.data;
    final draft = data.draft;
    final error = data.editError;
    final roster = data.roster;
    final rows = state.rows;
    final editing = state.editing;
    void select(int index, {bool activate = false}) {
      if (!identical(_cubit.collectionState, state) ||
          data.roster != roster ||
          editing) {
        return;
      }
      _cubit.selectCollectionRow(index);
      if (activate) _cubit.activateCollection();
    }

    final cursor = data.selectedIndex;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(title: state.heading),
        if (data.actionError case final message?)
          Text(
            '⚠ $message',
            style: TextStyle(color: AppTheme.of(context).error),
          ),
        Expanded(
          child: ScrollableListShell(
            controller: _listController,
            itemCount: rows.length,
            itemBuilder: (_, index) {
              final row = rows[index];
              final selected = index == cursor;
              final edit = selected && editing;
              return Hoverable(
                onTap: () => select(index),
                onActivate: () => select(index, activate: true),
                builder: (context, {required hovered}) => switch (row) {
                  _ when state is CollectionValueEditState =>
                    CollectionFieldRow(
                      label: row.label,
                      description: '',
                      value: '',
                      selected: true,
                      editing: true,
                      secret:
                          data.valueKey.field is KeyValueField &&
                          (data.valueKey.field as KeyValueField).maskValues,
                      controller: _editController,
                      error: error,
                      onConfirm: _cubit.confirmEdit,
                    ),
                  CollectionField(address: final address?) => ConfigRow(
                    address: address,
                    resolver: resolver,
                    isSelected: selected,
                    isEditing: edit,
                    hovered: hovered,
                    editController: edit ? _editController : null,
                    editError: edit ? error : null,
                    onConfirm: _cubit.confirmEdit,
                  ),
                  CollectionField(:final key) => CollectionFieldRow(
                    label: row.label,
                    description: row.description,
                    value: key.field.formatValue(draft!.value(key)),
                    secret: key.field.secret,
                    selected: selected,
                    editing: edit,
                    hovered: hovered,
                    controller: edit ? _editController : null,
                    error: edit ? error : null,
                    onConfirm: _cubit.confirmEdit,
                  ),
                  _ => CollectionRow(
                    title: row.label,
                    subtitle: row.description,
                    isSelected: selected,
                    hovered: hovered,
                  ),
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Component _buildSettings(
    ConfigParamPage page,
    ConfigState state,
    AppThemeData appTheme,
    ConfigView resolver,
  ) {
    final rows = state.menuRows;
    final visual = <Component>[];
    final sections = page.sections;
    var index = 0;
    for (final section in sections) {
      if (sections.length > 1 && rows.isNotEmpty) {
        visual.add(
          SectionHeading(
            label: section.heading,
            suppressTopSpacer: identical(section, sections.first),
          ),
        );
      }
      for (var i = 0; i < section.rowCount; i++) {
        final position = index++;
        final row = rows[position];
        final selected = state.selectedIndex == position;
        final editing = state.editing && selected;
        visual.add(
          Hoverable(
            onTap: () => _selectRow(position),
            onActivate: () {
              if (row.address case final address?) {
                _activateRow(position, address);
              } else {
                _selectRow(position);
                _cubit.activateCollection();
              }
            },
            builder: (context, {required hovered}) {
              if (row.collection case final collection?) {
                return CollectionRow(
                  title: collection.heading,
                  subtitle: collection.collection.key.field.description,
                  isSelected: selected,
                  hovered: hovered,
                );
              }
              return ConfigRow(
                address: row.address!,
                resolver: resolver,
                isSelected: selected,
                isEditing: editing,
                hovered: hovered,
                editController: editing ? _editController : null,
                editError: editing ? state.editError : null,
                onConfirm: editing ? _cubit.confirmEdit : null,
              );
            },
          ),
        );
      }
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(title: page.label),
        Expanded(
          child: visual.isEmpty
              ? Center(
                  child: Text(
                    'No parameters.',
                    style: TextStyle(color: appTheme.muted),
                  ),
                )
              : ScrollableListShell(
                  controller: _listController,
                  itemCount: visual.length,
                  itemBuilder: (_, i) => visual[i],
                ),
        ),
      ],
    );
  }
}

extension on ConfigSection {
  int get rowCount => this is ConfigCollectionSection ? 1 : addresses.length;
}

/// [paramIdx] past the heading of its own section and of every section
/// before it.
int _visualIndexFor(ConfigParamPage page, int paramIdx) {
  var headings = 0;
  var remaining = paramIdx;
  for (final section in page.sections) {
    headings++;
    if (remaining < section.rowCount) break;
    remaining -= section.rowCount;
  }
  return paramIdx + headings;
}

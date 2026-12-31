import 'dart:async';

import 'package:bestie_palette_view/src/fuzzy.dart';
import 'package:bestie_palette_view/src/models/indexed_option.dart';
import 'package:bestie_palette_view/src/models/palette_row.dart';
import 'package:bestie_palette_view/src/models/pane_cursor.dart';
import 'package:bestie_palette_view/src/state/palette_cubit.dart';
import 'package:bestie_palette_view/src/state/palette_data.dart';
import 'package:bestie_palette_view/src/state/palette_input.dart';
import 'package:bestie_palette_view/src/state/palette_output.dart';
import 'package:command_protocol/command_protocol.dart';
import 'package:commands_use_case/commands_use_case.dart';
import 'package:intentions/intentions.dart';
import 'package:logic_blocks/logic_blocks.dart';

/// Follows the command session and keeps what the user has typed and
/// selected over it, handing every choice back to the session.
@PartOf(PaletteCubit)
final class PaletteLogic extends LogicBlock<PaletteState> {
  PaletteLogic({required CommandsUseCase commands}) : _commands = commands {
    set<CommandsUseCase>(commands);
    set(PaletteData(session: commands.session));
    set(ClosedState());
    set(BrowsingState());
    set(CollectingState());
    set(InvokingState());
    set(NavigatingPaneState());
    set(FilteringPaneState());
  }

  final CommandsUseCase _commands;

  StreamSubscription<CommandSession>? _sessions;

  @override
  void onStart() {
    _sessions = _commands.sessionStream.listen(
      (session) => input(SessionChanged(session)),
    );
  }

  @override
  void onStop() {
    unawaited(_sessions?.cancel());
    _sessions = null;
  }

  @override
  Transition getInitialState() => to<ClosedState>();
}

// ── States ────────────────────────────────────────────────

@model
sealed class PaletteState extends StateLogic<PaletteState> {
  PaletteState() {
    on<SessionChanged>((input) => _follow(input.session));
    on<ClosePalette>((_) {
      commands.end();
      return to<ClosedState>();
    });
  }

  PaletteData get data => get<PaletteData>();

  CommandsUseCase get commands => get<CommandsUseCase>();

  /// The session as last published.
  CommandSession get session => data.session;

  String get query => data.query;
  int get selectedIndex => data.selectedIndex;

  /// The breadcrumb for the open panes; empty when none are open.
  List<String> get paneTrail => switch (session) {
    CommandSessionCollecting(:final trail) ||
    CommandSessionInvoking(:final trail) ||
    CommandSessionPane(:final trail) => trail,
    CommandSessionClosed() || CommandSessionBrowsing() => const [],
  };

  bool get hasPanes => paneTrail.isNotEmpty;

  /// Moves to the state the session's new snapshot calls for, carrying the
  /// user's selections across when the snapshot is more of the same.
  Transition _follow(CommandSession next) {
    final previous = data.session;
    data.session = next;
    switch (next) {
      case CommandSessionClosed():
        if (this is OpenState) output(const CloseRequested());
        return to<ClosedState>();
      case CommandSessionBrowsing(:final entries):
        if (previous is CommandSessionClosed) {
          data
            ..resetBrowse()
            ..selectedIndex = entries.rows().firstAvailable;
        } else if (previous is CommandSessionBrowsing) {
          final before = previous.entries.rows(matching: query);
          final after = entries.rows(matching: query);
          final selected = before.elementAtOrNull(selectedIndex)?.command.id;
          final index = after.indexWhere((row) => row.command.id == selected);
          data.selectedIndex = index < 0 ? after.firstAvailable : index;
        }
        return _land<BrowsingState>();
      case CommandSessionCollecting(:final param, :final options):
        if (previous is! CommandSessionCollecting ||
            !identical(previous.param, param)) {
          data
            ..resetOptions()
            ..chipIndex = data.chipIndexFor(param);
        } else if (!identical(previous.options, options)) {
          data.toggled.removeWhere((index) => index >= options.length);
          final count = options.narrowed(param, data.optionQuery).length;
          if (count > 0 && data.selectedIndex >= count) {
            data.selectedIndex = count - 1;
          }
        }
        return _land<CollectingState>();
      case CommandSessionInvoking():
        return _land<InvokingState>();
      case CommandSessionPane(:final panes):
        data.cursors.removeWhere(
          (id, _) => !panes.any((pane) => pane.id == id),
        );
        for (final pane in panes) {
          (data.cursors[pane.id] ??= PaneCursor(pane.pane)).show(pane.content);
        }
        final visible = panes.last;
        final sameTop =
            previous is CommandSessionPane && previous.visible.id == visible.id;
        if (previous is CommandSessionPane && !sameTop) {
          output(CursorMoved(data.cursors[visible.id]!.selectedIndex));
        }
        if (sameTop && this is FilteringPaneState) return _updated();
        return _land<NavigatingPaneState>();
    }
  }

  /// Moves to [T], announcing the update when the palette is already there.
  Transition _land<T extends PaletteState>() {
    if (this is T) output(const PaletteStateUpdated());
    return to<T>();
  }

  Transition _updated() {
    output(const PaletteStateUpdated());
    return toSelf();
  }
}

@model
final class ClosedState extends PaletteState {
  ClosedState() {
    on<OpenPalette>((_) {
      final session = commands.session;
      if (session is CommandSessionClosed) {
        commands.open();
      } else {
        input(SessionChanged(session));
      }
      return toSelf();
    });
  }
}

/// Any state where the palette overlay is showing; hiding it (however
/// that happens) lands back on [ClosedState].
@model
sealed class OpenState extends PaletteState {}

/// The command list shows, each row following its command's status.
@model
final class BrowsingState extends OpenState {
  BrowsingState() {
    on<QueryChanged>((input) {
      if (input.query == data.query) return toSelf();
      data
        ..query = input.query
        ..selectedIndex = rows.firstAvailable;
      return _updated();
    });
    on<MoveSelection>((input) {
      final count = rows.length;
      if (count == 0) return toSelf();
      data.selectedIndex = (data.selectedIndex + input.delta).clamp(
        0,
        count - 1,
      );
      output(CursorMoved(data.selectedIndex));
      return _updated();
    });
    on<Activate>((_) {
      final visible = rows;
      if (visible.isEmpty) return toSelf();
      final row = visible[data.selectedIndex.clamp(0, visible.length - 1)];
      if (row.availability is Available) commands.activate(row.command);
      return toSelf();
    });
    on<RequestClose>((_) {
      output(const CloseRequested());
      return toSelf();
    });
  }

  CommandSessionBrowsing get _browsing => session as CommandSessionBrowsing;

  /// Why the last command run from the list was refused, if it was.
  String? get error => _browsing.error;

  /// The listed commands matching the query, laid out for the list.
  List<PaletteRow> get rows => _browsing.entries.rows(matching: data.query);
}

/// A command is collecting one parameter at a time.
@model
final class CollectingState extends OpenState {
  CollectingState() {
    on<OptionQueryChanged>((input) {
      if (input.query == data.optionQuery) return toSelf();
      data
        ..optionQuery = input.query
        ..selectedIndex = 0;
      if (currentParam case ChoiceParam(filter: SearchFilter())) {
        commands.searchOptions(input.query);
      }
      return _updated();
    });
    on<MoveSelection>((input) {
      final count = visibleOptions.length;
      if (count == 0) return toSelf();
      data.selectedIndex = (data.selectedIndex + input.delta).clamp(
        0,
        count - 1,
      );
      output(CursorMoved(data.selectedIndex));
      return _updated();
    });
    on<ChipCycled>((input) {
      if (currentParam case ChoiceParam(:final chips) when chips.isNotEmpty) {
        final count = chips.length;
        data.chipIndex = (data.chipIndex + input.delta) % count;
        data.selectedIndex = 0;
        commands.selectOptionScope(chips[data.chipIndex].value);
      }
      return _updated();
    });
    on<ToggleOption>((_) {
      if (currentParam is! MultiChoiceParam) return toSelf();
      final visible = visibleOptions;
      if (visible.isEmpty) return toSelf();
      final original =
          visible[data.selectedIndex.clamp(0, visible.length - 1)].index;
      if (!data.toggled.add(original)) data.toggled.remove(original);
      return _updated();
    });
    on<SubmitText>((input) {
      commands.submitText(input.text);
      return toSelf();
    });
    on<SubmitChoice>((_) {
      switch (currentParam) {
        case ConfirmParam():
          commands.confirm();
        case ChoiceParam():
          final visible = visibleOptions;
          if (visible.isEmpty) return toSelf();
          commands.submitChoice(
            visible[data.selectedIndex.clamp(0, visible.length - 1)].option,
          );
        case MultiChoiceParam():
          commands.submitChoices(data.toggled.toList()..sort());
        case TextParam() || NumberParam():
          break;
      }
      return toSelf();
    });
    on<Back>((_) {
      commands.back();
      return toSelf();
    });
  }

  CommandSessionCollecting get _collecting =>
      session as CommandSessionCollecting;

  Command get activeCommand => _collecting.command;

  Param get currentParam => _collecting.param;

  /// Why the last value offered was refused, if it was.
  String? get editError => _collecting.problem;

  Set<int> get toggled => data.toggled;

  /// The chip the current listing is under, when the param offers any.
  int get chipIndex => data.chipIndex;

  /// The current choice param's options matching the option query, best
  /// match first, each carrying its original index.
  List<IndexedOption> get visibleOptions =>
      _collecting.options.narrowed(currentParam, data.optionQuery);
}

/// A command is running with its answers.
@model
final class InvokingState extends OpenState {
  /// What to show while the command runs.
  String? get running => (session as CommandSessionInvoking).running;
}

/// A pane is showing: its breadcrumb, query, status band and rows.
@model
sealed class ViewingPaneState extends OpenState {
  ViewingPaneState() {
    on<QueryChanged>((input) {
      if (input.query == cursor.query) return toSelf();
      cursor.search(input.query);
      commands.searchPane(input.query);
      return _land<FilteringPaneState>();
    });
    on<MoveSelection>((input) {
      cursor.select(cursor.selectedIndex + input.delta);
      output(CursorMoved(cursor.selectedIndex));
      return _land<NavigatingPaneState>();
    });
    on<Activate>((_) => runKey(const PrimaryKey()));
    on<Back>((_) {
      commands.back();
      return toSelf();
    });
  }

  /// The printable key that hands the keyboard to the query field when the
  /// row's own actions would otherwise claim what is typed.
  static const filterKey = '/';

  PaneSnapshot get visible => (session as CommandSessionPane).visible;

  /// Where the user is in the visible pane.
  PaneCursor get cursor => data.cursors[visible.id]!;

  Pane get pane => visible.pane;

  @override
  String get query => cursor.query;

  @override
  int get selectedIndex => cursor.selectedIndex;

  /// Why the pane's last action or stream failed, if it did.
  String? get error => visible.error;

  PaneStatus? get status => visible.status;

  /// The action still running, if any; other actions wait for it.
  PaneAction? get pendingAction => visible.pendingAction;

  /// Whether the pane has yet to list anything.
  bool get loading => visible.loading;

  /// Whether the pane takes a typed query.
  bool get hasQuery => pane.filter != PaneFilter.none;

  /// The pane's sections narrowed to the rows matching the query when the
  /// palette does the filtering, keeping section and row order.
  List<PaneSection> get visibleSections => cursor.visibleSections;

  /// Every visible row in listing order.
  List<PaneRow> get visibleRows => cursor.visibleRows;

  PaneRow? get selectedRow => cursor.selectedRow;

  /// The selected row's actions a key press can run right now.
  List<PaneAction> get liveActions;

  /// The band's actions a key press can run right now.
  List<PaneAction> get bandActions;

  /// Whether the footer should offer [filterKey].
  bool get offersFilterKey;

  /// Whether a press of [char] belongs to the pane rather than to the query
  /// field.
  bool claimsKey(String char);

  /// What [key] runs: the selected row's action for it, else the band's.
  PaneAction? actionFor(PaneKey key) =>
      selectedRow?.actionFor(key) ?? bandActions.forKey(key);

  /// Runs the action for [key], when there is one.
  Transition runKey(PaneKey key) {
    final action = actionFor(key);
    if (action != null) commands.runPaneAction(action);
    return toSelf();
  }
}

/// The pane's list has the keyboard: printable keys bound to the selected
/// row or the band run their actions, and any other typing goes to the
/// query.
@model
final class NavigatingPaneState extends ViewingPaneState {
  NavigatingPaneState() {
    on<PaneKeyPressed>((input) {
      final key = CharKey(input.char);
      if (actionFor(key) != null) return runKey(key);
      if (!claimsKey(input.char)) return toSelf();
      return to<FilteringPaneState>();
    });
  }

  @override
  List<PaneAction> get liveActions => selectedRow?.actions ?? const [];

  @override
  List<PaneAction> get bandActions => status?.actions ?? const [];

  @override
  bool get offersFilterKey =>
      hasQuery &&
      [...liveActions, ...bandActions].any((action) => !action.primary);

  @override
  bool claimsKey(String char) =>
      actionFor(CharKey(char)) != null ||
      (hasQuery && char == ViewingPaneState.filterKey);
}

/// The pane's query field has the keyboard: everything printable is typed,
/// and only Enter runs the selected row's action.
@model
final class FilteringPaneState extends ViewingPaneState {
  @override
  List<PaneAction> get liveActions => [
    ?selectedRow?.actionFor(const PrimaryKey()),
  ];

  @override
  List<PaneAction> get bandActions => const [];

  @override
  bool get offersFilterKey => false;

  @override
  bool claimsKey(String char) => false;
}

/// Narrows a choice param's options to what the user typed.
extension on List<Option<Object?>> {
  /// The options matching [query], best match first when [param] leaves the
  /// ranking to the palette, each carrying its original index.
  List<IndexedOption> narrowed(Param param, String query) {
    final ranksHere =
        param is ChoiceParam && param.filter is FuzzyFilter && query.isNotEmpty;
    if (!ranksHere) {
      return [
        for (var index = 0; index < length; index++)
          IndexedOption(index: index, option: this[index]),
      ];
    }
    final ranked = fuzzyRank(query, [
      for (final option in this) option.keywords,
    ]);
    return [
      for (final index in ranked)
        IndexedOption(index: index, option: this[index]),
    ];
  }
}

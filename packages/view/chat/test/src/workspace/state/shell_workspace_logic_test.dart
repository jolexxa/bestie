import 'dart:async';

import 'package:agentic_terminal/agentic_terminal.dart';
import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_cubit.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_data.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_input.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_output.dart';
import 'package:bestie_chat_view/src/workspace/state/shell_workspace_state.dart';
import 'package:bestie_shell_use_case/bestie_shell_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:shell_repository/shell_repository.dart';
import 'package:test/test.dart';

class _MockShellUseCase extends Mock implements ShellUseCase {}

class _MockAppUseCase extends Mock implements AppUseCase {}

class _MockTerminalHost extends Mock implements TerminalHost {}

const _request = ShellSessionRequest(
  workingDirectory: '/home/cow',
  executable: '/opt/bestie/bin/brush',
  environment: {'SHELL': '/opt/bestie/bin/brush'},
  rows: 24,
  cols: 80,
  scrollbackBytes: 4096,
);

/// A host whose spawn never settles.
TerminalHost _inertHost() {
  final host = _MockTerminalHost();
  when(
    () => host.spawn(
      executable: _request.executable,
      arguments: _request.arguments,
      environment: _request.environment,
      launchMode: _request.launchMode,
      rows: _request.rows,
      cols: _request.cols,
      scrollbackBytes: _request.scrollbackBytes,
      forwardHostResize: _request.forwardHostResize,
    ),
  ).thenAnswer((_) => Completer<TerminalSpawnResult>().future);
  return host;
}

ShellSessionSummary _summary(
  String id, {
  String title = 'zsh',
  ShellSessionStatus status = ShellSessionStatus.running,
}) => ShellSessionSummary(
  workingDirectory: '/home/cow',
  id: id,
  title: title,
  status: status,
  kind: ShellSessionKind.interactive,
);

void main() {
  setUpAll(() => registerFallbackValue(KeyFocus.chat));

  late _MockShellUseCase shell;
  late _MockAppUseCase app;
  late StreamController<void> toggles;
  late StreamController<List<ShellSessionSummary>> roster;
  late ShellWorkspaceLogic logic;

  ShellSession session(String id) =>
      InteractiveShell(id: id, host: _inertHost(), request: _request);

  setUp(() {
    shell = _MockShellUseCase();
    roster = StreamController<List<ShellSessionSummary>>.broadcast();
    when(() => shell.userShells).thenReturn(const []);
    when(() => shell.userShellsStream).thenAnswer((_) => roster.stream);
    when(() => shell.close(any())).thenAnswer((_) async {});
    app = _MockAppUseCase();
    toggles = StreamController<void>.broadcast();
    when(() => app.workspaceToggles).thenAnswer((_) => toggles.stream);
    when(() => app.uiState).thenReturn(const UiState());
    logic = ShellWorkspaceLogic(shell: shell, app: app, split: true);
  });

  tearDown(() async {
    logic.stop();
    await roster.close();
    await toggles.close();
  });

  ShellWorkspaceState open(String id) {
    final live = session(id);
    when(
      () => shell.openUserShell(
        rows: any(named: 'rows'),
        cols: any(named: 'cols'),
      ),
    ).thenReturn(live);
    when(() => shell.userShells).thenReturn([_summary(id)]);
    logic.input(const PaneSized(rows: 24, cols: 80));
    return logic.input(const OpenShell());
  }

  group('initial state', () {
    test('starts on the details tab, the chat with the keys', () {
      when(() => shell.userShells).thenReturn([_summary('s1')]);
      final state = logic.start();
      expect(state, isA<ChatFocusedState>());
      expect(state.activeId, detailsTabId);
      expect(state.chatFocused, isTrue);
      expect(state.keysInChat, isTrue);
      expect(state.workspaceFocused, isFalse);
      expect(state.keysInWorkspace, isFalse);
      expect(state.terminalFocused, isFalse);
      expect(state.workspaceLit, isFalse);
      expect(state.split, isTrue);
      expect(state.shells.single.id, 's1');
    });

    test('activeShell and activeSession are null on the details tab', () {
      final state = logic.start();
      expect(state.activeShell, isNull);
      expect(state.activeSession, isNull);
    });
  });

  group('OpenShell', () {
    test('brings a closed workspace on screen', () {
      final closed = ShellWorkspaceLogic(shell: shell, app: app, split: false);
      addTearDown(closed.stop);
      closed.start();
      final live = session('s1');
      when(
        () => shell.openUserShell(
          rows: any(named: 'rows'),
          cols: any(named: 'cols'),
        ),
      ).thenReturn(live);
      when(() => shell.userShells).thenReturn([_summary('s1')]);
      final state = closed.input(const OpenShell());
      expect(state.open, isTrue);
      expect(state.activeId, 's1');
    });

    test('opens through the use case at the pane size and takes the keys '
        'over the workspace', () {
      logic.start();
      final state = open('s1');
      expect(state, isA<TerminalOverWorkspaceState>());
      expect(state.activeId, 's1');
      expect(state.terminalFocused, isTrue);
      expect(state.workspaceFocused, isTrue);
      expect(state.keysInWorkspace, isFalse);
      expect(state.workspaceLit, isTrue);
      verify(() => shell.openUserShell(rows: 24, cols: 80)).called(1);
    });

    test('a size report is kept quietly for the next shell', () {
      final updates = <StateUpdated>[];
      final binding = logic.bind()..onOutput<StateUpdated>(updates.add);
      addTearDown(binding.dispose);
      logic.start();

      final state = logic.input(const PaneSized(rows: 10, cols: 38));
      expect(state.paneRows, 10);
      expect(state.paneCols, 38);
      expect(updates, isEmpty);
    });

    test('activeSession resolves the new session through the use case', () {
      logic.start();
      final live = session('s1');
      when(
        () => shell.openUserShell(
          rows: any(named: 'rows'),
          cols: any(named: 'cols'),
        ),
      ).thenReturn(live);
      when(() => shell.userShells).thenReturn([_summary('s1')]);
      when(() => shell.sessionFor('s1')).thenReturn(live);
      final state = logic.input(const OpenShell());
      expect(state.activeShell?.id, 's1');
      expect(state.activeSession, same(live));
    });
  });

  group('SelectTab', () {
    test('back to details keeps the shell running', () {
      logic.start();
      open('s1');
      final state = logic.input(const SelectTab(detailsTabId));
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.activeId, detailsTabId);
      verifyNever(() => shell.close(any()));
    });

    test('onto a shell tab gives the workspace the keys, not the shell', () {
      logic.start();
      open('s1');
      logic.input(const SelectTab(detailsTabId));
      final state = logic.input(const SelectTab('s1'));
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.activeId, 's1');
    });

    test('the shown tab still takes the keys', () {
      logic.start();
      final state = logic.input(const SelectTab(detailsTabId));
      expect(state, isA<WorkspaceFocusedState>());
    });

    test('brings a closed workspace on screen', () {
      final closed = ShellWorkspaceLogic(shell: shell, app: app, split: false);
      addTearDown(closed.stop);
      closed.start();
      final state = closed.input(const SelectTab(detailsTabId));
      expect(state.open, isTrue);
      expect(state, isA<WorkspaceFocusedState>());
    });

    test('an unknown id is a no-op', () {
      logic.start();
      final state = logic.input(const SelectTab('nope'));
      expect(state, isA<ChatFocusedState>());
    });
  });

  group('CloseTab', () {
    ShellWorkspaceState openThree() {
      logic.start();
      open('s1');
      open('s2');
      open('s3');
      when(() => shell.userShells).thenReturn(
        [_summary('s1'), _summary('s2'), _summary('s3')],
      );
      return logic.input(
        RosterUpdated(
          [_summary('s1'), _summary('s2'), _summary('s3')],
        ),
      );
    }

    test('tears the shell down through the use case', () {
      logic.start();
      open('s1');
      logic.input(const CloseTab('s1'));
      verify(() => shell.close('s1')).called(1);
    });

    test('closing the shown tab shows the one that followed it', () {
      openThree();
      logic.input(const SelectTab('s2'));
      final state = logic.input(const CloseTab('s2'));
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.activeId, 's3');
    });

    test('closing the last tab shows the one before it, and a terminal '
        'that had the keys hands them to the workspace', () {
      openThree();
      final state = logic.input(const CloseTab('s3'));
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.activeId, 's2');
    });

    test('closing the only shell shows the last pinned tab', () {
      logic.start();
      open('s1');
      logic.input(const PinnedTabsSynced([detailsTabId, propertiesTabId]));
      final state = logic.input(const CloseTab('s1'));
      expect(state.activeId, propertiesTabId);
    });

    test('closing a background tab keeps the selection and the keys', () {
      openThree();
      final state = logic.input(const CloseTab('s1'));
      expect(state, isA<TerminalOverWorkspaceState>());
      expect(state.activeId, 's3');
      expect(state.shells.map((s) => s.id), ['s2', 's3']);
    });

    test('closing the only tab with only Details pinned shows Details', () {
      logic.start();
      open('s1');
      final state = logic.input(const CloseTab('s1'));
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.activeId, detailsTabId);
      expect(state.shells, isEmpty);
    });

    test('an unknown id is a no-op', () {
      logic.start();
      open('s1');
      final state = logic.input(const CloseTab('nope'));
      expect(state, isA<TerminalOverWorkspaceState>());
      verifyNever(() => shell.close('nope'));
    });
  });

  group('CloseShownShell', () {
    test('closes the shell on screen', () {
      logic.start();
      open('s1');
      final state = logic.input(const CloseShownShell());
      verify(() => shell.close('s1')).called(1);
      expect(state.activeId, detailsTabId);
    });

    test('closes nothing on a pinned tab', () {
      logic.start();
      final state = logic.input(const CloseShownShell());
      verifyNever(() => shell.close(any()));
      expect(state.activeId, detailsTabId);
    });
  });

  group('RosterUpdated', () {
    test('a session closed elsewhere folds its tab away', () {
      logic.start();
      open('s1');
      final state = logic.input(const RosterUpdated([]));
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.activeId, detailsTabId);
      expect(state.shells, isEmpty);
    });

    test('a shown session closed elsewhere hands its place to the one '
        'that followed it', () {
      logic.start();
      open('s1');
      open('s2');
      open('s3');
      logic
        ..input(RosterUpdated([_summary('s1'), _summary('s2'), _summary('s3')]))
        ..input(const SelectTab('s2'));
      final state = logic.input(
        RosterUpdated([_summary('s1'), _summary('s3')]),
      );
      expect(state.activeId, 's3');
    });

    test('a shown session closed elsewhere with the one that followed it '
        'hands its place to the next tab still open', () {
      logic.start();
      open('s1');
      open('s2');
      open('s3');
      open('s4');
      logic
        ..input(
          RosterUpdated([
            _summary('s1'),
            _summary('s2'),
            _summary('s3'),
            _summary('s4'),
          ]),
        )
        ..input(const SelectTab('s2'));
      final state = logic.input(
        RosterUpdated([_summary('s1'), _summary('s4')]),
      );
      expect(state.activeId, 's4');
      expect(state.activeShell?.id, 's4');
    });

    test('a shown session closed elsewhere with every tab after it hands '
        'its place to the nearest one before it', () {
      logic.start();
      open('s1');
      open('s2');
      open('s3');
      logic
        ..input(RosterUpdated([_summary('s1'), _summary('s2'), _summary('s3')]))
        ..input(const SelectTab('s2'));
      final state = logic.input(RosterUpdated([_summary('s1')]));
      expect(state.activeId, 's1');
      expect(state.activeShell?.id, 's1');
    });

    test('a shell that exits keeps its tab on screen', () {
      logic.start();
      open('s1');
      final state = logic.input(
        RosterUpdated([_summary('s1', status: ShellSessionStatus.exited)]),
      );
      expect(state, isA<TerminalOverWorkspaceState>());
      expect(state.activeId, 's1');
      expect(state.shells.single.status, ShellSessionStatus.exited);
    });

    test('a session closed elsewhere leaves the chat its keys', () {
      logic.start();
      open('s1');
      logic.input(const ClickedAt(ClickRegion.chat));
      final state = logic.input(const RosterUpdated([]));
      expect(state, isA<ChatFocusedState>());
    });

    test('a retitle updates the roster and asks for a rebuild', () {
      logic.start();
      open('s1');
      final outputs = <ShellWorkspaceOutput>[];
      final binding = logic.bind()..onOutput<StateUpdated>(outputs.add);
      final state = logic.input(
        RosterUpdated([_summary('s1', title: 'vim')]),
      );
      expect(state, isA<TerminalOverWorkspaceState>());
      expect(state.shells.single.title, 'vim');
      expect(outputs, hasLength(1));
      binding.dispose();
    });

    test('a shrink that keeps the shown shell keeps the selection', () {
      logic.start();
      open('s1');
      open('s2');
      final state = logic.input(RosterUpdated([_summary('s2')]));
      expect(state, isA<TerminalOverWorkspaceState>());
      expect(state.activeId, 's2');
    });
  });

  group('ClickedAt', () {
    test('a press that hands the chat its keys back says so, until the '
        'next press', () {
      logic.start();
      expect(logic.value.pressFocusedChat, isFalse);

      logic.input(const ClickedAt(ClickRegion.workspace));
      expect(logic.value.pressFocusedChat, isFalse);
      expect(
        logic.input(const ClickedAt(ClickRegion.chat)).pressFocusedChat,
        isTrue,
      );
      expect(
        logic.input(const ClickedAt(ClickRegion.chat)).pressFocusedChat,
        isFalse,
      );
    });

    test('a click in the chat gives it the keys', () {
      logic.start();
      open('s1');
      final state = logic.input(const ClickedAt(ClickRegion.chat));
      expect(state, isA<ChatFocusedState>());
      expect(state.terminalFocused, isFalse);
      expect(state.activeId, 's1');
    });

    test('a click in the workspace gives it the keys', () {
      logic.start();
      open('s1');
      final state = logic.input(const ClickedAt(ClickRegion.workspace));
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.keysInWorkspace, isTrue);
    });

    test('a click on the terminal takes the keys from the chat and gives '
        'them back', () {
      logic.start();
      open('s1');
      logic.input(const ClickedAt(ClickRegion.chat));
      final taken = logic.input(const ClickedAt(ClickRegion.terminal));
      expect(taken, isA<TerminalOverChatState>());
      expect(taken.chatFocused, isTrue);
      expect(taken.keysInChat, isFalse);
      expect(taken.workspaceLit, isTrue);

      final back = logic.input(const ToggleTerminalInput());
      expect(back, isA<ChatFocusedState>());
    });

    test('a click on the terminal takes the keys from the workspace and '
        'gives them back', () {
      logic.start();
      open('s1');
      logic.input(const ClickedAt(ClickRegion.workspace));
      final taken = logic.input(const ClickedAt(ClickRegion.terminal));
      expect(taken, isA<TerminalOverWorkspaceState>());

      final back = logic.input(const ToggleTerminalInput());
      expect(back, isA<WorkspaceFocusedState>());
    });

    test('a click on the terminal while it has the keys changes nothing', () {
      logic.start();
      final state = open('s1');
      expect(logic.input(const ClickedAt(ClickRegion.terminal)), same(state));
    });

    test('a terminal click with no shell shown is a workspace click', () {
      logic.start();
      final state = logic.input(const ClickedAt(ClickRegion.terminal));
      expect(state, isA<WorkspaceFocusedState>());
    });

    test('a click elsewhere changes nothing', () {
      final state = logic.start();
      expect(logic.input(const ClickedAt(ClickRegion.elsewhere)), same(state));
    });
  });

  group('ToggleTerminalInput', () {
    test('hands the shown shell the keys', () {
      logic.start();
      open('s1');
      logic.input(const ClickedAt(ClickRegion.chat));
      final state = logic.input(const ToggleTerminalInput());
      expect(state, isA<TerminalOverWorkspaceState>());
    });

    test('changes nothing on a pinned tab', () {
      final state = logic.start();
      expect(logic.input(const ToggleTerminalInput()), same(state));
    });
  });

  group('KeyFocus', () {
    test('each focus tells the app where the keys went', () {
      final told = <KeyFocus>[];
      when(() => app.focus(any())).thenAnswer(
        (invocation) =>
            told.add(invocation.positionalArguments.single as KeyFocus),
      );
      logic
        ..start()
        ..input(const ToggleFocus());
      open('s1');
      logic
        ..input(const ToggleTerminalInput())
        ..input(const ToggleFocus());
      expect(told, [
        KeyFocus.chat,
        KeyFocus.workspace,
        KeyFocus.terminal,
        KeyFocus.workspace,
        KeyFocus.chat,
      ]);
    });
  });

  group('ToggleFocus and FocusChat', () {
    test('Tab steps into the workspace and back out, Esc out too', () {
      final updates = <StateUpdated>[];
      final binding = logic.bind()..onOutput<StateUpdated>(updates.add);
      addTearDown(binding.dispose);
      logic.start();

      final entered = logic.input(const ToggleFocus());
      expect(entered, isA<WorkspaceFocusedState>());
      expect(entered.open, isTrue);

      final left = logic.input(const ToggleFocus());
      expect(left, isA<ChatFocusedState>());
      expect(left.open, isTrue);

      logic.input(const ToggleFocus());
      expect(logic.input(const FocusChat()), isA<ChatFocusedState>());
      expect(updates, hasLength(4));
      verifyNever(() => app.rememberWorkspaceOpen(open: any(named: 'open')));
    });

    test('stepping in keeps the tab on show', () {
      logic.start();
      open('s1');
      logic.input(const ClickedAt(ClickRegion.chat));
      final state = logic.input(const ToggleFocus());
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.activeId, 's1');
      expect(state.terminalFocused, isFalse);
    });

    test('stepping in opens a closed workspace and remembers it', () {
      logic
        ..start()
        ..input(const ToggleOpen());
      final state = logic.input(const ToggleFocus());
      expect(state.open, isTrue);
      verify(() => app.rememberWorkspaceOpen(open: true)).called(1);
    });

    test('a terminal with the keys keeps them', () {
      logic.start();
      open('s1');
      expect(
        logic.input(const ToggleFocus()),
        isA<TerminalOverWorkspaceState>(),
      );
    });

    test('below the split, stepping out takes the workspace off screen', () {
      final single = ShellWorkspaceLogic(shell: shell, app: app, split: false);
      addTearDown(single.stop);
      single
        ..start()
        ..input(const ToggleFocus());
      expect(single.value.open, isTrue);

      final state = single.input(const ToggleFocus());
      expect(state, isA<ChatFocusedState>());
      expect(state.open, isFalse);
    });
  });

  group('PinnedTabsSynced', () {
    test('adopts the pinned tabs the selection can show', () {
      logic.start();
      final state = logic.input(
        const PinnedTabsSynced([propertiesTabId, detailsTabId]),
      );
      expect(state.pinnedIds, [propertiesTabId, detailsTabId]);
    });

    test('an unchanged set asks for no rebuild', () {
      logic.start();
      final outputs = <ShellWorkspaceOutput>[];
      final binding = logic.bind()..onOutput<StateUpdated>(outputs.add);
      logic.input(const PinnedTabsSynced([detailsTabId]));
      expect(outputs, isEmpty);
      binding.dispose();
    });

    test('falls back to Details when the sticky tab is dropped', () {
      logic
        ..start()
        ..input(const PinnedTabsSynced([propertiesTabId, detailsTabId]))
        ..input(const SelectTab(propertiesTabId));
      expect(logic.value.activeId, propertiesTabId);

      final state = logic.input(const PinnedTabsSynced([detailsTabId]));
      expect(state.activeId, detailsTabId);
    });

    test('opens on {} when the selection has no output', () {
      logic.start();
      final state = logic.input(const PinnedTabsSynced([propertiesTabId]));
      expect(state.pinnedIds, [propertiesTabId]);
      expect(state.activeId, propertiesTabId);
    });

    test('leaves a running shell in front', () {
      logic.start();
      open('s1');
      final state = logic.input(
        const PinnedTabsSynced([propertiesTabId, detailsTabId]),
      );
      expect(state, isA<TerminalOverWorkspaceState>());
      expect(state.activeId, 's1');
      expect(state.pinnedIds, [propertiesTabId, detailsTabId]);
    });
  });

  group('PinnedAreaShown', () {
    test('brings the pinned area forward past a shell, which gives up the '
        'keys to the workspace it took them from', () {
      logic.start();
      open('s1');
      final state = logic.input(const PinnedAreaShown());
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.activeId, detailsTabId);
    });

    test('a shell that took the keys from the chat gives them back', () {
      logic.start();
      open('s1');
      logic
        ..input(const ClickedAt(ClickRegion.chat))
        ..input(const ClickedAt(ClickRegion.terminal));
      expect(logic.input(const PinnedAreaShown()), isA<ChatFocusedState>());
    });

    test('keeps the keys in the chat', () {
      logic.start();
      expect(logic.input(const PinnedAreaShown()), isA<ChatFocusedState>());
    });

    test('keeps the keys in the workspace', () {
      logic
        ..start()
        ..input(const ToggleFocus());
      expect(
        logic.input(const PinnedAreaShown()),
        isA<WorkspaceFocusedState>(),
      );
    });

    test('reveals whichever pinned tab is sticky', () {
      logic
        ..start()
        ..input(const PinnedTabsSynced([propertiesTabId, detailsTabId]))
        ..input(const SelectTab(propertiesTabId));
      open('s1');
      final state = logic.input(const PinnedAreaShown());
      expect(state.activeId, propertiesTabId);
    });

    test('opens a closed workspace at the split', () {
      logic
        ..start()
        ..input(const ToggleOpen());
      final state = logic.input(const PinnedAreaShown());
      expect(state.open, isTrue);
      verify(() => app.rememberWorkspaceOpen(open: true)).called(1);
    });

    test('leaves a closed workspace closed below the split', () {
      final single = ShellWorkspaceLogic(shell: shell, app: app, split: false);
      addTearDown(single.stop);
      single.start();
      expect(single.input(const PinnedAreaShown()).open, isFalse);
    });
  });

  group('ToggleOpen', () {
    test('takes the workspace off screen and brings it back', () {
      final updates = <StateUpdated>[];
      final binding = logic.bind()..onOutput<StateUpdated>(updates.add);
      addTearDown(binding.dispose);
      expect(logic.start().open, isTrue);

      expect(logic.input(const ToggleOpen()).open, isFalse);
      expect(logic.input(const ToggleOpen()).open, isTrue);
      expect(updates, hasLength(2));
    });

    test('closing takes the keys back to the chat', () {
      logic
        ..start()
        ..input(const ToggleFocus());
      final state = logic.input(const ToggleOpen());
      expect(state, isA<ChatFocusedState>());
      expect(state.open, isFalse);
    });

    test('opening at the split leaves the keys where they were', () {
      logic
        ..start()
        ..input(const ToggleOpen());
      expect(logic.input(const ToggleOpen()), isA<ChatFocusedState>());
    });

    test('opening over the chat hands the keys to the workspace', () {
      final single = ShellWorkspaceLogic(shell: shell, app: app, split: false);
      addTearDown(single.stop);
      single.start();
      final state = single.input(const ToggleOpen());
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.open, isTrue);
    });

    test('follows the app asking for the workspace until it stops', () async {
      expect(logic.start().open, isTrue);

      toggles.add(null);
      await Future<void>.delayed(Duration.zero);
      expect(logic.value.open, isFalse);

      logic.stop();
      expect(toggles.hasListener, isFalse);
    });

    test('seeds closed below the split, whatever was remembered', () {
      when(() => app.uiState).thenReturn(const UiState(workspaceOpen: true));
      final closed = ShellWorkspaceLogic(shell: shell, app: app, split: false);
      addTearDown(closed.stop);
      expect(closed.start().open, isFalse);
    });

    test('seeds at the split as the workspace was last left', () {
      when(() => app.uiState).thenReturn(const UiState(workspaceOpen: false));
      final closed = ShellWorkspaceLogic(shell: shell, app: app, split: true);
      addTearDown(closed.stop);
      expect(closed.start().open, isFalse);
    });

    test('remembers each toggle at the split', () {
      logic
        ..start()
        ..input(const ToggleOpen());
      verify(() => app.rememberWorkspaceOpen(open: false)).called(1);
      logic.input(const ToggleOpen());
      verify(() => app.rememberWorkspaceOpen(open: true)).called(1);
    });

    test('remembers nothing below the split', () {
      final single = ShellWorkspaceLogic(shell: shell, app: app, split: false);
      addTearDown(single.stop);
      single
        ..start()
        ..input(const ToggleOpen());
      verifyNever(() => app.rememberWorkspaceOpen(open: any(named: 'open')));
    });
  });

  group('the split handle', () {
    test('seeds the remembered share', () {
      when(
        () => app.uiState,
      ).thenReturn(const UiState(workspaceFraction: 0.6));
      final remembered = ShellWorkspaceLogic(
        shell: shell,
        app: app,
        split: true,
      );
      addTearDown(remembered.stop);
      expect(remembered.start().splitFraction, 0.6);
    });

    test('follows a drag and asks for a rebuild each step', () {
      final updates = <StateUpdated>[];
      final binding = logic.bind()..onOutput<StateUpdated>(updates.add);
      addTearDown(binding.dispose);
      expect(logic.start().splitFraction, isNull);

      expect(logic.input(const SplitDragged(0.55)).splitFraction, 0.55);
      expect(logic.input(const SplitDragged(0.5)).splitFraction, 0.5);
      expect(updates, hasLength(2));
      verifyNever(() => app.rememberWorkspaceSplit(any()));
    });

    test('remembers the share once the drag ends', () {
      logic
        ..start()
        ..input(const SplitDragged(0.55))
        ..input(const SplitDragged(0.5))
        ..input(const SplitDragEnded());
      verify(() => app.rememberWorkspaceSplit(0.5)).called(1);
    });

    test('a release without a drag remembers nothing', () {
      logic
        ..start()
        ..input(const SplitDragEnded());
      verifyNever(() => app.rememberWorkspaceSplit(any()));
    });
  });

  group('SplitSizeChanged', () {
    test('closes the workspace below the split and reopens it above', () {
      final updates = <StateUpdated>[];
      final binding = logic.bind()..onOutput<StateUpdated>(updates.add);
      addTearDown(binding.dispose);
      logic.start();

      expect(logic.input(const SplitSizeChanged(split: false)).open, isFalse);
      expect(logic.input(const SplitSizeChanged(split: true)).open, isTrue);
      expect(updates, hasLength(2));
      verifyNever(() => app.rememberWorkspaceOpen(open: any(named: 'open')));
    });

    test('reopens above the split as the workspace was last left', () {
      logic.start();
      when(() => app.uiState).thenReturn(const UiState(workspaceOpen: false));
      logic.input(const SplitSizeChanged(split: false));
      expect(logic.input(const SplitSizeChanged(split: true)).open, isFalse);
    });

    test('a toggle below the split is not remembered', () {
      logic
        ..start()
        ..input(const SplitSizeChanged(split: false))
        ..input(const ToggleOpen());
      verifyNever(() => app.rememberWorkspaceOpen(open: any(named: 'open')));
    });

    test('a shell tab steps behind the pinned area below the split and the '
        'chat takes the keys', () {
      logic.start();
      open('s1');
      final state = logic.input(const SplitSizeChanged(split: false));
      expect(state, isA<ChatFocusedState>());
      expect(state.split, isFalse);
      expect(state.activeId, detailsTabId);
      expect(state.shells.single.id, 's1');
    });

    test('a shell tab stays up with its keys at the split', () {
      logic.start();
      open('s1');
      final state = logic.input(const SplitSizeChanged(split: true));
      expect(state, isA<TerminalOverWorkspaceState>());
      expect(state.activeId, 's1');
    });
  });

  group('NextTab', () {
    setUp(() {
      logic
        ..start()
        ..input(const PinnedTabsSynced([propertiesTabId, detailsTabId]));
    });

    test('steps along the pinned tabs, then the shells, and wraps, the '
        'workspace keeping the keys', () {
      when(() => shell.userShells).thenReturn([_summary('s1')]);
      logic.input(RosterUpdated([_summary('s1')]));
      expect(logic.value.activeId, detailsTabId);

      var state = logic.input(const NextTab());
      expect(state.activeId, 's1');
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.terminalFocused, isFalse);

      state = logic.input(const NextTab());
      expect(state.activeId, propertiesTabId);
      expect(state, isA<WorkspaceFocusedState>());
    });

    test('opens a closed workspace on the next tab', () {
      logic.input(const ToggleOpen());
      final state = logic.input(const NextTab());
      expect(state.open, isTrue);
      expect(state.activeId, propertiesTabId);
      expect(state, isA<WorkspaceFocusedState>());
    });

    test('below the split, steps the pinned tabs alone', () {
      final single = ShellWorkspaceLogic(shell: shell, app: app, split: false);
      addTearDown(single.stop);
      when(() => shell.userShells).thenReturn([_summary('s1')]);
      single
        ..start()
        ..input(const PinnedTabsSynced([propertiesTabId, detailsTabId]))
        ..input(RosterUpdated([_summary('s1')]));

      expect(single.input(const NextTab()).activeId, propertiesTabId);
      expect(single.input(const NextTab()).activeId, detailsTabId);
    });

    test('a single tab stays put without a repaint', () {
      logic.input(const PinnedTabsSynced([detailsTabId]));
      final updates = <StateUpdated>[];
      final binding = logic.bind()..onOutput<StateUpdated>(updates.add);
      addTearDown(binding.dispose);

      final state = logic.input(const NextTab());
      expect(state.activeId, detailsTabId);
      expect(state, isA<WorkspaceFocusedState>());
      expect(updates, isEmpty);
    });
  });

  group('CycleView', () {
    setUp(() {
      logic
        ..start()
        ..input(const PinnedTabsSynced([propertiesTabId, detailsTabId]));
    });

    test('runs Chat, then each pinned tab, and wraps both ways', () {
      expect(logic.value.activeId, detailsTabId);

      var state = logic.input(const CycleView(1));
      expect(state.open, isFalse);
      expect(state, isA<ChatFocusedState>());

      state = logic.input(const CycleView(1));
      expect(state.open, isTrue);
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.activeId, propertiesTabId);

      state = logic.input(const CycleView(1));
      expect(state.activeId, detailsTabId);

      state = logic.input(const CycleView(-1));
      expect(state.activeId, propertiesTabId);

      state = logic.input(const CycleView(-1));
      expect(state.open, isFalse);

      state = logic.input(const CycleView(-1));
      expect(state.open, isTrue);
      expect(state.activeId, detailsTabId);
    });

    test('leaves a shell behind for the pinned tab it lands on', () {
      open('s1');
      final state = logic.input(const CycleView(1));
      expect(state, isA<WorkspaceFocusedState>());
      expect(state.activeShell, isNull);
    });
  });

  group('ShellWorkspaceCubit', () {
    late ShellWorkspaceCubit cubit;

    setUp(() {
      cubit = ShellWorkspaceCubit(logic: logic);
      addTearDown(cubit.close);
    });

    test('splitDragged follows the handle', () {
      cubit.splitDragged(0.4);
      expect(cubit.state.splitFraction, 0.4);
    });

    test('splitDragEnded remembers the share', () {
      cubit
        ..splitDragged(0.4)
        ..splitDragEnded();
      verify(() => app.rememberWorkspaceSplit(0.4)).called(1);
    });

    test('splitSizeChanged takes the workspace off a narrow screen', () {
      cubit.splitSizeChanged(split: false);
      expect(cubit.state.open, isFalse);
    });

    test('cycleView steps onto the pinned tabs', () {
      cubit
        ..splitSizeChanged(split: false)
        ..cycleView(1);
      expect(cubit.state.open, isTrue);
      expect(cubit.state.activeId, detailsTabId);
    });
  });

  group('roster subscription', () {
    test('published rosters flow in as inputs', () async {
      logic.start();
      roster.add([_summary('s1')]);
      await Future<void>.delayed(Duration.zero);
      expect(logic.value.shells.single.id, 's1');
    });

    test('stopping cancels the subscription', () async {
      logic
        ..start()
        ..stop();
      roster.add([_summary('s1')]);
      await Future<void>.delayed(Duration.zero);
      expect(roster.hasListener, isFalse);
    });
  });
}

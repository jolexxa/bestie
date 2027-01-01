import 'dart:math';

import 'package:bestie_chat_view/src/state/models/approval_choice.dart';
import 'package:bestie_chat_view/src/view/components/approval_prompt_row.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:bestie_ui/testing.dart';
import 'package:nocterm/nocterm.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';
import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

const _size = Size(80, 8);

const _ask = FilesystemApproval(
  id: 'write-access-1',
  path: '/home/cow/.pub-cache',
  shownPath: '~/.pub-cache',
  reason: 'dart pub get needs to fill the package cache',
  identity: ToolCallIdentity(
    conversationId: 'session',
    agentId: 'primary',
    responseId: 'response',
    callId: 'write-access-1',
  ),
);

Component _themed(Component child, {int? rows}) => AppTheme(
  data: appThemeDefault,
  child: TuiTheme(
    data: appThemeDefault.tui,
    child: ThemeEffects(
      enabled: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (rows == null)
            child
          else
            SizedBox(height: rows.toDouble(), child: child),
          const Text('below'),
        ],
      ),
    ),
  ),
);

void main() {
  group('ApprovalPromptRow', () {
    late int allowed;
    late int denied;

    setUp(() {
      allowed = 0;
      denied = 0;
    });

    Component row({ApprovalChoice choice = ApprovalChoice.deny}) =>
        ApprovalPromptRow(
          request: _ask,
          choice: choice,
          onAllow: () => allowed++,
          onDeny: () => denied++,
          random: Random(1),
        );

    /// Where the label of the allow button starts, past its padding.
    const allowX = 2;

    /// Where the label of the deny button starts: past the allow button, its
    /// padding, and the gap.
    final denyX =
        allowX +
        ApprovalPromptRow.allowLabel.length +
        2 +
        ApprovalPromptRow.buttonGap.toInt() +
        2;
    const buttonY = 5;

    test('puts the question, the reason, the asker, and the answers', () async {
      await testNocterm('write access prompt', size: _size, (tester) async {
        await tester.pumpComponent(
          _themed(row()),
        );

        expect(tester.terminalState, containsText(ApprovalPromptRow.title));
        expect(tester.terminalState, containsText('under ~/.pub-cache'));
        expect(tester.terminalState, containsText('future sessions?'));
        expect(tester.terminalState, containsText('Reason: dart pub get'));
        expect(tester.terminalState, containsText('Asked by: the main agent'));
        expect(
          tester.terminalState,
          containsText(ApprovalPromptRow.allowLabel),
        );
        expect(
          tester.terminalState,
          containsText(ApprovalPromptRow.denyLabel),
        );
      });
    });

    test('offers one launch and exposes every command line safely', () async {
      const request = CommandApproval(
        id: 'outside',
        command: 'dart run\nsecond\x1b[2J',
        directory: '/work',
        exclusiveGpu: true,
        reason: 'runtime',
        identity: ToolCallIdentity(
          conversationId: 'session',
          agentId: 'child',
          responseId: 'response',
          callId: 'call',
        ),
      );
      final prompt = approvalText(ApprovalPromptRow.questionFor(request));
      expect(prompt, contains(r'second\u001b[2J'));
      expect(prompt, contains('children'));
      expect(prompt, contains('GPU'));
      await testNocterm('one command', size: _size, (tester) async {
        await tester.pumpComponent(
          _themed(
            ApprovalPromptRow(
              request: request,
              choice: ApprovalChoice.deny,
              onAllow: () => allowed++,
              onDeny: () => denied++,
            ),
          ),
        );
        expect(tester.terminalState, containsText('Outside sandbox'));
        expect(tester.terminalState, containsText('Allow once'));
        expect(tester.terminalState, containsText('dart run'));
      });
    });

    test('distinguishes a persistent file from a directory tree', () {
      const file = FilesystemApproval(
        id: 'f',
        identity: ToolCallIdentity(
          conversationId: 'session',
          agentId: 'child',
          responseId: 'response',
          callId: 'f',
        ),
        reason: 'test',
        mode: AccessMode.read,
        kind: TargetKind.file,
        path: '/one',
        shownPath: '/one',
      );
      final text = ApprovalPromptRow.questionFor(file);
      expect(text, contains('read and execute only the file /one'));
      expect(text, contains('future sessions'));
      expect(text, isNot(contains('write')));
    });

    test('sets the title in the error colors on a glitter bar', () async {
      await testNocterm('write access bar', size: _size, (tester) async {
        await tester.pumpComponent(
          _themed(row()),
        );

        final title = tester.terminalState.getCellAt(
          ApprovalPromptRow.inset + 1,
          0,
        );
        expect(title?.char, '⛨');
        expect(title?.style.color, appThemeDefault.danger.onSolid);
        expect(title?.style.backgroundColor, appThemeDefault.danger.solid);
        final glitter = tester.terminalState.getCellAt(
          _size.width.toInt() - 1,
          0,
        );
        expect(glitter?.char, glitterGlyphs.first);
        expect(glitter?.style.backgroundColor, appThemeDefault.danger.solid);
      });
    });

    test('takes six rows when the room is open', () async {
      await testNocterm('write access height', size: _size, (tester) async {
        await tester.pumpComponent(
          _themed(row()),
        );

        expect(
          tester.terminalState.getCellAt(0, ApprovalPromptRow.idealRows)?.char,
          'b',
        );
      });
    });

    test(
      'in three rows keeps the title, one question line and the answers',
      () async {
        await testNocterm('write access short', size: _size, (tester) async {
          await tester.pumpComponent(_themed(row(), rows: 3));

          final rows = screenText(tester).split('\n');
          expect(rows[0], contains(ApprovalPromptRow.title));
          expect(rows[1], contains('Allow all agents'));
          expect(rows[2], contains(ApprovalPromptRow.denyLabel));
          expect(rows[3], 'below');
          expect(screenText(tester), isNot(contains('Reason:')));
        });
      },
    );

    test('in one row keeps only the answers', () async {
      await testNocterm('write access one row', size: _size, (tester) async {
        await tester.pumpComponent(_themed(row(), rows: 1));

        final rows = screenText(tester).split('\n');
        expect(rows[0], contains(ApprovalPromptRow.allowLabel));
        expect(rows[0], contains(ApprovalPromptRow.denyLabel));
        expect(rows[1], 'below');
      });
    });

    test('fills the answer focus rests on', () async {
      await testNocterm('write access focus', size: _size, (tester) async {
        await tester.pumpComponent(_themed(row()));
        final deny = tester.terminalState.getCellAt(denyX, buttonY);
        expect(deny?.char, 'n');
        expect(deny?.style.backgroundColor, appThemeDefault.accent.solid);
        final allow = tester.terminalState.getCellAt(allowX, buttonY);
        expect(allow?.char, 'y');
        expect(allow?.style.color, appThemeDefault.danger.solid);
        expect(
          allow?.style.backgroundColor,
          isNot(appThemeDefault.danger.solid),
        );

        await tester.pumpComponent(
          _themed(row(choice: ApprovalChoice.allow)),
        );

        expect(
          tester.terminalState
              .getCellAt(allowX, buttonY)
              ?.style
              .backgroundColor,
          appThemeDefault.danger.solid,
        );
        expect(
          tester.terminalState.getCellAt(denyX, buttonY)?.style.backgroundColor,
          isNot(appThemeDefault.accent.solid),
        );
      });
    });

    test('a click on an answer gives it', () async {
      await testNocterm('write access click', size: _size, (tester) async {
        await tester.pumpComponent(_themed(row()));

        await tester.tap(allowX, buttonY);
        expect(allowed, 1);
        expect(denied, 0);

        await tester.tap(denyX, buttonY);
        expect(denied, 1);
      });
    });

    test('names a subagent as the asker', () {
      expect(
        ApprovalPromptRow.askerFor(
          const FilesystemApproval(
            id: 'write-access-2',
            path: '/home/cow/.cargo',
            shownPath: '~/.cargo',
            reason: 'cargo build',
            identity: ToolCallIdentity(
              conversationId: 'session',
              agentId: 'subagent-1',
              responseId: 'response',
              callId: 'write-access-2',
            ),
          ),
        ),
        'a subagent',
      );
    });
  });
}

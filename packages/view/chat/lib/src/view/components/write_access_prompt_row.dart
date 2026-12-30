import 'dart:math' as math;

import 'package:bestie_chat_view/src/state/models/write_access_choice.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

/// Stands in for the text field while an agent's ask for write access
/// awaits the user.
@view
class WriteAccessPromptRow extends StatefulComponent {
  const WriteAccessPromptRow({
    required this.request,
    required this.choice,
    required this.onAllow,
    required this.onDeny,
    this.random,
    super.key,
  });

  /// What the title bar says.
  static const String title = '⛨ Write access requested';

  /// The captions of the two answers.
  static const String allowLabel = 'y Allow';
  static const String denyLabel = 'n Deny';

  /// Cells between the two buttons.
  static const double buttonGap = 2;

  /// Rows kept for the question, so the answers always sit at the bottom of
  /// the slot however long the path is.
  static const int questionRows = 2;

  /// Cells between the bar's left edge and the title.
  static const int inset = 1;

  /// Rows the prompt takes when the room allows.
  static const int idealRows = 6;

  /// The prompt's rows, first to go first when the room is short.
  static const List<DropStep<WriteAccessPromptPart>> steps = [
    DropStep.remove(WriteAccessPromptPart.asker),
    DropStep.remove(WriteAccessPromptPart.reason),
    DropStep.shrink(WriteAccessPromptPart.question, to: 1),
    DropStep.remove(WriteAccessPromptPart.question),
    DropStep.remove(WriteAccessPromptPart.title),
  ];

  static const DropOrder<WriteAccessPromptPart> order = DropOrder(
    parts: [
      DropPart(WriteAccessPromptPart.title, ideal: 1),
      DropPart(WriteAccessPromptPart.question, ideal: questionRows),
      DropPart(WriteAccessPromptPart.reason, ideal: 1),
      DropPart(WriteAccessPromptPart.asker, ideal: 1),
      DropPart(WriteAccessPromptPart.answers, ideal: 1),
    ],
    steps: steps,
  );

  /// The question put to the user for [request].
  static String questionFor(ApprovalRequest request) =>
      request is! FilesystemApproval
      ? 'Command approval unavailable.'
      : '${request.create ? "Create ${request.path} and allow" : "Allow"} '
            'all agents to read, execute and write under ${request.shownPath} '
            'in this and future sessions?';

  /// Who is asking, in the user's terms.
  static String askerFor(ApprovalRequest request) =>
      request.agentId == primaryAgentSessionId
      ? 'the main agent'
      : 'a subagent';

  final ApprovalRequest request;

  /// Which answer keyboard focus rests on.
  final WriteAccessChoice choice;

  /// The answers, pressed by mouse.
  final VoidCallback onAllow;
  final VoidCallback onDeny;

  /// Passed through to the glitter for deterministic tests.
  final math.Random? random;

  @override
  State<WriteAccessPromptRow> createState() => _WriteAccessPromptRowState();
}

/// The prompt's rows, top to bottom.
enum WriteAccessPromptPart { title, question, reason, asker, answers }

class _WriteAccessPromptRowState extends State<WriteAccessPromptRow>
    with GlitterClock {
  @override
  Component build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.maxHeight.isFinite
          ? constraints.maxHeight.toInt()
          : WriteAccessPromptRow.idealRows;
      final layout = WriteAccessPromptRow.order.fit(room);
      final theme = AppTheme.of(context);
      final request = component.request;
      final muted = TextStyle(color: theme.textMuted);
      final questionRows = layout.extentOf(WriteAccessPromptPart.question);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (layout.shows(WriteAccessPromptPart.title))
            SizedBox(
              height: 1,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: GlitterField(
                      tick: tick,
                      random: component.random,
                      palette: GlitterPalette.error,
                    ),
                  ),
                  Positioned(
                    left: WriteAccessPromptRow.inset.toDouble(),
                    top: 0,
                    child: Text(
                      ' ${WriteAccessPromptRow.title} ',
                      style: TextStyle(
                        color: theme.danger.onSolid,
                        backgroundColor: theme.danger.solid,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (questionRows != null)
            SizedBox(
              height: questionRows.toDouble(),
              child: Text(
                WriteAccessPromptRow.questionFor(request),
                maxLines: questionRows,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: theme.text),
              ),
            ),
          if (layout.shows(WriteAccessPromptPart.reason))
            Text(
              'Reason: ${request.reason}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: muted,
            ),
          if (layout.shows(WriteAccessPromptPart.asker))
            Text(
              'Asked by: ${WriteAccessPromptRow.askerFor(request)}',
              style: muted,
            ),
          Row(
            children: [
              AppButton(
                label: WriteAccessPromptRow.allowLabel,
                onPressed: component.onAllow,
                color: theme.danger.solid,
                onColor: theme.danger.onSolid,
                selected: component.choice.allows,
                dense: true,
              ),
              const SizedBox(width: WriteAccessPromptRow.buttonGap),
              AppButton(
                label: WriteAccessPromptRow.denyLabel,
                onPressed: component.onDeny,
                selected: !component.choice.allows,
                dense: true,
              ),
            ],
          ),
        ],
      );
    },
  );
}

import 'dart:math' as math;

import 'package:bestie_chat_view/src/state/models/approval_choice.dart';
import 'package:bestie_ui/bestie_ui.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

/// Stands in for the text field while an agent's permission request
/// awaits the user.
@view
class ApprovalPromptRow extends StatefulComponent {
  const ApprovalPromptRow({
    required this.request,
    required this.choice,
    required this.onAllow,
    required this.onDeny,
    this.controller,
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

  /// The question put to the user for [request].
  static String questionFor(ApprovalRequest request) => switch (request) {
    CommandApproval() => request.prompt,
    FilesystemApproval() =>
      '${request.create ? "Create ${request.path} and allow" : "Allow"} '
          'all agents to ${request.rights} ${request.shownPath} '
          '${_duration(request.scope)}?',
  };

  static String _duration(GrantScope scope) => scope == GrantScope.session
      ? 'for this session'
      : 'in this and future sessions';

  /// Who is asking, in the user's terms.
  static String askerFor(ApprovalRequest request) =>
      request.agentId == primaryAgentSessionId
      ? 'the main agent'
      : 'a subagent';

  final ApprovalRequest request;
  final ScrollController? controller;

  /// Which answer keyboard focus rests on.
  final ApprovalChoice choice;

  /// The answers, pressed by mouse.
  final VoidCallback onAllow;
  final VoidCallback onDeny;

  /// Passed through to the glitter for deterministic tests.
  final math.Random? random;

  @override
  State<ApprovalPromptRow> createState() => _ApprovalPromptRowState();
}

class _ApprovalPromptRowState extends State<ApprovalPromptRow>
    with GlitterClock {
  late final ScrollController _scroll =
      component.controller ?? ScrollController();
  @override
  void initState() {
    super.initState();
    _scroll.scrollToStart();
  }

  @override
  void dispose() {
    if (component.controller == null) _scroll.dispose();
    super.dispose();
  }

  @override
  Component build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = constraints.maxHeight.isFinite
          ? constraints.maxHeight.toInt()
          : ApprovalPromptRow.idealRows;

      final theme = AppTheme.of(context);
      final request = component.request;
      final title = switch (request) {
        CommandApproval() => '⛨ Outside sandbox · ↑↓ Review',
        FilesystemApproval(mode: AccessMode.read) => '⛨ Read access requested',
        FilesystemApproval() => ApprovalPromptRow.title,
      };
      final command = request is CommandApproval;
      final muted = TextStyle(color: theme.textMuted);
      final details = room.clamp(0, ApprovalPromptRow.idealRows) - 2;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (room >= 3)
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
                    left: ApprovalPromptRow.inset.toDouble(),
                    top: 0,
                    child: Text(
                      ' $title ',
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
          if (room >= 2)
            SizedBox(
              height: math.max(1, details).toDouble(),
              child: AppScrollbar(
                controller: _scroll,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  controller: _scroll,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 1),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          approvalText(ApprovalPromptRow.questionFor(request)),
                          style: TextStyle(color: theme.text),
                        ),
                        Text(
                          'Reason: ${approvalText(request.reason)}',
                          style: muted,
                        ),
                        Text(
                          'Asked by: ${ApprovalPromptRow.askerFor(request)} '
                          '(${approvalText(request.agentId)})',
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          Row(
            children: [
              if (!command || room >= 3)
                AppButton(
                  label: command
                      ? 'y Allow once'
                      : ApprovalPromptRow.allowLabel,
                  onPressed: component.onAllow,
                  color: theme.danger.solid,
                  onColor: theme.danger.onSolid,
                  selected: component.choice.allows,
                  dense: true,
                ),
              const SizedBox(width: ApprovalPromptRow.buttonGap),
              AppButton(
                label: ApprovalPromptRow.denyLabel,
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

import 'package:agents_use_case/agents_use_case.dart';
import 'package:bestie_chat_view/src/state/chat_input.dart';
import 'package:bestie_chat_view/src/state/chat_logic.dart';
import 'package:bestie_chat_view/src/state/chat_output.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart' hide useCase;
import 'package:logic_bloc_adapter/logic_bloc_adapter.dart';
import 'package:sandbox_use_case/sandbox_use_case.dart';

@viewModel
class ChatCubit extends LogicBloc<ChatState> {
  ChatCubit({required ChatLogic logic}) : super(logic) {
    binding.onOutput<StateUpdated>((_) => emit(state));
  }

  void cycleReasoning() => get<AgentsUseCase>().cycleReasoning();

  void toggleDebugView() => input(const ToggleDebugView());

  void initialize() {
    input(const Start());
  }

  void submit(String message, {int revision = 0, String? draftId}) {
    if (message.trim().isEmpty) return;
    input(Submit(message, revision: revision, draftId: draftId));
  }

  void cancel() => input(const Cancel());

  void recallDraft() => input(const RecallDraft());

  void clear() => input(const Clear());

  void escapePressed() => input(const EscapePressed());

  void enterRewind() => input(const EnterRewind());

  void rewindMoveUp() => input(const RewindMoveUp());

  void rewindMoveDown() => input(const RewindMoveDown());

  void confirmRewind() => input(const ConfirmRewind());

  void cancelRewind() => input(const CancelRewind());

  void selectTimelineItem(int index) => input(SelectTimelineItem(index));

  void revealTimelineItem(int index) => input(RevealTimelineItem(index));

  /// PgUp ([up]) or PgDn, landing on [landing] when the view offers a row.
  void pageTimeline({required bool up, int? landing}) =>
      input(PageTimeline(up: up, landing: landing));

  /// Steps the inspector's cursor [delta] cards along its thread.
  void inspectorMove(int delta) => input(MoveInspectorCursor(delta));

  /// Puts the inspector's cursor on card [card].
  void inspectorPlace(int card) => input(PlaceInspectorCursor(card));

  /// Opens what the inspector's cursor rests on.
  void inspectorActivate() => input(const ActivateInspectorCard());

  /// Climbs out of a drilled step to its thread.
  void inspectorBack() => input(const ClimbInspector());

  /// Puts the inspector's cursor back on the thread's end.
  void inspectorResumeFollowing() => input(const ResumeInspectorFollowing());

  /// Points the inspector at the turn in flight.
  void inspectorGoLive() => input(const FollowLiveTurn());

  void enterAgentsZone() => input(const EnterAgentsZone());

  void zoneUp() => input(const ZoneUp());

  void zoneDown() => input(const ZoneDown());

  void zoneIntoJobs() => input(const ZoneIntoJobs());

  void zoneBackToAgents() => input(const ZoneBackToAgents());

  void zoneStop() => input(const ZoneStop());

  void dismissVoice(AgentSessionId id) => input(DismissVoice(id));

  void selectZoneAgent(int index) => input(SelectZoneAgent(index));

  void selectZoneJob(int index) => input(SelectZoneJob(index));

  void answerSandboxSetup(SandboxSetupAction action) =>
      get<SandboxUseCase>().answerSetup(action);

  void allowApproval(String id) => input(AnswerApproval(id, allow: true));

  void denyApproval(String id) => input(AnswerApproval(id, allow: false));

  void toggleApprovalChoice() => input(const ToggleApprovalChoice());

  void confirmApproval(String id) => input(ConfirmApproval(id));

  @override
  Future<void> close() async {
    if (isClosed) return;
    input(const Dispose());
    return super.close();
  }
}

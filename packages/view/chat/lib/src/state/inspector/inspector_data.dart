import 'package:bestie_chat_view/src/state/inspector/turn_face.dart';
import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';

/// Mutable blackboard data for the inspector logic block.
@model
final class InspectorData {
  /// The rows and turns as the chat last reshaped them.
  ConversationTimeline timeline = ConversationTimeline.empty;

  /// The turn a turn view shows, and a drilled item's way back.
  int turnIndex = 0;

  TurnFace face = TurnFace.prompt;

  /// The card the turn view's cursor rests on.
  int cursor = 0;

  /// The row an item view shows.
  int itemIndex = 0;

  /// The call whose background job a job view shows.
  String? jobCallId;

  void reset() {
    timeline = ConversationTimeline.empty;
    turnIndex = 0;
    face = TurnFace.prompt;
    cursor = 0;
    itemIndex = 0;
    jobCallId = null;
  }
}

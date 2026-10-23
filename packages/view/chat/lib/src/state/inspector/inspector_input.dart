import 'package:conversation_protocol/conversation_protocol.dart';
import 'package:intentions/intentions.dart';

/// Inputs to the inspector logic block.
@model
sealed class InspectorInput {
  const InspectorInput();
}

/// The chat's rows changed shape: the subject re-anchors on what it showed.
@model
final class TimelineReshaped extends InspectorInput {
  const TimelineReshaped(this.timeline);

  final ConversationTimeline timeline;
}

/// The user deliberately put the chat's cursor on row [itemIndex].
@model
final class ShowSelection extends InspectorInput {
  const ShowSelection(this.itemIndex);

  final int itemIndex;
}

/// A key paged the chat's cursor onto row [itemIndex]: a step shows as its
/// card in the thread rather than on its own.
@model
final class BrowseSelection extends InspectorInput {
  const BrowseSelection(this.itemIndex);

  final int itemIndex;
}

/// The user sent a message: the inspector follows the turn it opened.
@model
final class ShowSubmittedTurn extends InspectorInput {
  const ShowSubmittedTurn();
}

/// Step the cursor [delta] cards along the thread; from a drilled item's
/// top, `-1` reaches the way back and `+1` returns to the body.
@model
final class MoveCursor extends InspectorInput {
  const MoveCursor(this.delta);

  final int delta;
}

/// Put the cursor on card [card].
@model
final class PlaceCursor extends InspectorInput {
  const PlaceCursor(this.card);

  final int card;
}

/// Put the cursor back on the thread's last card, where it follows a live
/// turn.
@model
final class ResumeFollowing extends InspectorInput {
  const ResumeFollowing();
}

/// Open what the cursor rests on: a step drills in, an excerpt jumps the
/// chat to its message, the way back climbs out.
@model
final class Activate extends InspectorInput {
  const Activate();
}

/// Climb out of a drilled item to the thread it came from.
@model
final class Back extends InspectorInput {
  const Back();
}

/// Follow the turn in flight.
@model
final class GoLive extends InspectorInput {
  const GoLive();
}

/// Forget everything: the conversation was swapped out.
@model
final class ResetInspector extends InspectorInput {
  const ResetInspector();
}

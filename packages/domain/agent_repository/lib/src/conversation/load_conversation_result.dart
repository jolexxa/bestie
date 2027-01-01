import 'package:intentions/intentions.dart';

/// Outcome of swapping a saved conversation into the primary session.
@model
sealed class LoadConversationResult {
  const LoadConversationResult();
}

/// The conversation is now the primary session's history.
@model
final class ConversationLoaded extends LoadConversationResult {
  const ConversationLoaded();
}

@model
final class ConversationBusy extends LoadConversationResult {
  const ConversationBusy();
}

/// The session ended or a later history edit replaced this request.
@model
final class ConversationSuperseded extends LoadConversationResult {
  const ConversationSuperseded();
}

@model
sealed class ConversationLoadFailure extends LoadConversationResult {
  const ConversationLoadFailure();
}

@model
final class InvalidConversationId extends ConversationLoadFailure {
  const InvalidConversationId();
}

@model
final class ConversationUnreadable extends ConversationLoadFailure {
  const ConversationUnreadable();
}

/// Nothing is saved under that id.
@model
final class ConversationNotFound extends ConversationLoadFailure {
  const ConversationNotFound();
}

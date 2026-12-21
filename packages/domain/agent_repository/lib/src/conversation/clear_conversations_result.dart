import 'package:intentions/intentions.dart';

@model
sealed class ClearConversationsResult {
  const ClearConversationsResult();
}

@model
final class ConversationsCleared extends ClearConversationsResult {
  const ConversationsCleared();
}

@model
final class ClearConversationsFailed extends ClearConversationsResult {
  const ClearConversationsFailed(this.reason);
  final String reason;
}

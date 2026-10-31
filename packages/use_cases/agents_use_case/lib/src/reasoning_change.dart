import 'package:intentions/intentions.dart';

/// What came of asking for a reasoning mode.
@model
sealed class ReasoningChange {
  const ReasoningChange(this.mode);

  final String mode;
}

/// The model offers [mode], and it is the one in use now.
@model
final class ReasoningSet extends ReasoningChange {
  const ReasoningSet(super.mode);
}

/// The model does not offer [mode], so the one in use stayed.
@model
final class ReasoningNotOffered extends ReasoningChange {
  const ReasoningNotOffered(super.mode);
}

/// The answer to a request to give an agent's sequence back.
sealed class AgentCloseOutcome {
  const AgentCloseOutcome();

  bool get confirmed => this is AgentLeaseClosed || this is AgentLeaseUnknown;

  /// A failure takes precedence over queued work in a bulk release.
  AgentCloseOutcome combine(AgentCloseOutcome next) {
    if (next is AgentCloseFailed || confirmed) return next;
    return this;
  }
}

final class AgentLeaseClosed extends AgentCloseOutcome {
  const AgentLeaseClosed();
}

/// No agent with that id holds a lease.
final class AgentLeaseUnknown extends AgentCloseOutcome {
  const AgentLeaseUnknown();
}

/// Release is queued and must be checked again after inference resumes.
final class AgentClosePending extends AgentCloseOutcome {
  const AgentClosePending();
}

/// The allocation must remain owned until a retry confirms its release.
final class AgentCloseFailed extends AgentCloseOutcome {
  const AgentCloseFailed({required this.message});

  final String message;
}

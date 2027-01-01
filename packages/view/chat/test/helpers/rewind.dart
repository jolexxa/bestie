import 'package:agent_repository/agent_repository.dart';
import 'package:agentic_session/agentic_session.dart'
    show PositionChanged, RewindDraft;

RewindTarget target(String entryId) => RewindTarget(
  openId: 'current',
  sessionId: '101',
  admissionId: 'input-$entryId',
  responseId: 'response-$entryId',
  entryId: entryId,
);

Rewound rewound(RewindTarget target) => Rewound(
  RewindDraft(
    id: 'draft',
    original: PositionChanged(
      id: target.admissionId,
      agentId: 'primary',
      previousId: null,
      responseId: target.responseId,
    ),
  ),
  const {},
);

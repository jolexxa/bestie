import 'package:tool_protocol/tool_protocol.dart'
    show ToolDefinition, ToolDefinitions;

/// The tool name an agent calls to start a subagent.
const String agentStartName = 'agent_start';

/// The tool name an agent calls to stop a subagent it started.
const String agentEndName = 'agent_end';

/// The tool name an agent calls to pull a finished subagent's output.
const String agentReadName = 'agent_read';

/// The tool name an agent calls to tell another agent something.
const String agentMessageName = 'agent_message';

/// The `include` argument selecting a subagent's working history.
const String agentTranscriptView = 'transcript';

/// Starts a subagent. Answered by the use case, since starting one needs the
/// agent runtime and the roster.
const ToolDefinition agentStartDefinition = ToolDefinition(
  name: agentStartName,
  description:
      'Start a subagent on a self-contained subtask. It works independently '
      'with its own tools. This returns at once with its id, NOT its result: '
      'a message arrives when it finishes, and agent_read reads what it '
      'wrote. Keep working, answer the user, or start more while it runs.',
  parameters: <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'prompt': <String, Object?>{
        'type': 'string',
        'description': 'The complete, standalone task for the subagent.',
      },
      'title': <String, Object?>{
        'type': 'string',
        'description': 'A short name for the subagent shown in the UI.',
      },
    },
    'required': <String>['prompt', 'title'],
  },
  onProgress: r'Starting agent: ${title}',
  onSuccess: r'Started agent: ${title}',
  onError: r'Could not start agent: ${title}',
);

/// Stops a running subagent.
const ToolDefinition agentEndDefinition = ToolDefinition(
  name: agentEndName,
  description:
      'Stop a running subagent. This returns at once; a message follows once '
      'it has stopped.',
  parameters: <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'id': <String, Object?>{
        'type': 'string',
        'description': 'The id agent_start gave the subagent.',
      },
    },
    'required': <String>['id'],
  },
  onProgress: r'Ending agent ${id}',
  onSuccess: r'Ended agent: ${id}',
  onError: r'Could not end agent ${id}',
);

/// Reads a finished subagent's output from the transcripts the domain keeps.
const ToolDefinition agentReadDefinition = ToolDefinition(
  name: agentReadName,
  description:
      "Read a finished subagent's output. Wait for its message first. Call "
      'again only to continue a paged answer.',
  parameters: <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'id': <String, Object?>{
        'type': 'string',
        'description': 'The id agent_start gave the subagent.',
      },
      'after': <String, Object?>{
        'type': 'string',
        'description': 'Cursor from a previous read. Omit to start at the top.',
      },
      'include': <String, Object?>{
        'type': 'string',
        'enum': <String>['answer', agentTranscriptView],
        'description':
            "'answer' (default), or 'transcript' for the whole working "
            'history, which is large.',
      },
    },
    'required': <String>['id'],
  },
  onProgress: r'Reading agent ${id}',
  onSuccess: r'Read agent ${id}',
  onError: r'Could not read agent ${id}',
);

/// Tells another running agent something, which it reads at its next step.
const ToolDefinition agentMessageDefinition = ToolDefinition(
  name: agentMessageName,
  description:
      'Send a message to another running agent. It reads the message at its '
      'next step, or starts on it when idle. The primary agent is "primary"; '
      'a subagent goes by the id agent_start gave it.',
  parameters: <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'to': <String, Object?>{
        'type': 'string',
        'description': 'The id of the agent to message.',
      },
      'text': <String, Object?>{
        'type': 'string',
        'description': 'What to tell it.',
      },
    },
    'required': <String>['to', 'text'],
  },
  onProgress: r'Messaging ${to}',
  onSuccess: r'Messaged ${to}',
  onError: r'Could not message ${to}',
);

/// What the primary agent may call to run its subagents and talk to them.
final ToolDefinitions primaryAgentToolDefinitions = ToolDefinitions([
  agentStartDefinition,
  agentEndDefinition,
  agentReadDefinition,
  agentMessageDefinition,
]);

/// What a subagent may call: it talks to other agents but starts none.
final ToolDefinitions subagentAgentToolDefinitions = ToolDefinitions([
  agentMessageDefinition,
]);

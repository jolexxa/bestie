import 'package:tool_protocol/tool_protocol.dart'
    show ToolDefinition, ToolDefinitions, ToolRequirement;

const viewImageName = 'view_image';
const viewImageDefinition = ToolDefinition(
  name: viewImageName,
  requirements: {ToolRequirement.imageInput},
  description:
      'Inspect a local PNG or JPEG image. Use this when asked about an '
      'image file. Give its absolute path or a path relative to the workspace. '
      'Read the file again if it changes.',
  parameters: {
    'type': 'object',
    'properties': {
      'path': {'type': 'string'},
    },
    'required': ['path'],
    'additionalProperties': false,
  },
  onProgress: r'Reading ${path:basename}',
  onSuccess: r'Viewed ${path:basename}',
  onError: r'Could not view ${path:basename}',
);

/// The tool name an agent calls to start a subagent.
const String agentStartName = 'agent_start';

/// The tool name an agent calls to stop a subagent it started.
const String agentEndName = 'agent_end';

/// The tool name an agent calls to pull a finished subagent's output.
const String agentReadName = 'agent_read';

/// The tool name an agent calls to tell another agent something.
const String agentMessageName = 'agent_message';
const String agentWatchName = 'agent_watch';

/// The `include` argument selecting a subagent's working history.
const String agentTranscriptView = 'transcript';

/// Starts a subagent. Answered by the use case, since starting one needs the
/// agent runtime and the roster.
const ToolDefinition agentStartDefinition = ToolDefinition(
  name: agentStartName,
  description:
      'Start a subagent on a standalone subtask. Returns at once, not its '
      'result: a message arrives when it finishes. Keep working meanwhile.',
  parameters: <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'prompt': <String, Object?>{
        'type': 'string',
        'description': 'The complete task.',
      },
      'name': <String, Object?>{
        'type': 'string',
        'description': 'Unique, up to 6 characters, e.g. SCOUT.',
      },
    },
    'required': <String>['name', 'prompt'],
  },
  onProgress: r'Starting agent ${name}',
  onSuccess: r'Started agent: ${name}',
  onError: r'Could not start agent ${name}',
);

/// Stops a running subagent.
const ToolDefinition agentEndDefinition = ToolDefinition(
  name: agentEndName,
  liveArguments: {'target'},
  description: 'Stop an assignment by target. A message follows once it stops.',
  parameters: <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'target': <String, Object?>{'type': 'string'},
    },
    'required': <String>['target'],
  },
  onProgress: r'Ending agent ${target}',
  onSuccess: r'Ended agent: ${target}',
  onError: r'Could not end agent ${target}',
);

/// Reads a finished subagent's output from the transcripts the domain keeps.
const ToolDefinition agentReadDefinition = ToolDefinition(
  name: agentReadName,
  liveArguments: {'target', 'after'},
  description:
      'Use an assignment target to read its answer or transcript, or '
      'visible activity and watch references while it runs. VOICE may '
      'read recent BESTIE messages and activity, then use after for updates.',
  parameters: <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'target': <String, Object?>{'type': 'string'},
      'after': <String, Object?>{
        'type': 'string',
        'description': 'Cursor to continue a paged read.',
      },
      'include': <String, Object?>{
        'type': 'string',
        'enum': <String>['answer', agentTranscriptView],
        'description': "'transcript' adds its whole, large history.",
      },
    },
    'required': <String>['target'],
  },
  onProgress: r'Reading agent ${target}',
  onSuccess: r'Read agent ${target}',
  onError: r'Could not read agent ${target}',
);

const ToolDefinition agentMessageDefinition = ToolDefinition(
  name: agentMessageName,
  liveArguments: {'target'},
  description:
      'Use lookup with name first. Then send with target and text. '
      'BESTIE can wake with an idle wake target and a task as text.',
  parameters: {
    'type': 'object',
    'properties': {
      'action': {
        'type': 'string',
        'enum': ['lookup', 'send', 'wake'],
      },
      'name': {'type': 'string'},
      'target': {'type': 'string'},
      'text': {'type': 'string'},
    },
    'required': ['action'],
    'additionalProperties': false,
  },
  onProgress: r'Agent message ${action}',
  onSuccess: r'Agent message ${action} completed',
  onError: r'Agent message ${action} failed',
);

const ToolDefinition agentWatchDefinition = ToolDefinition(
  name: agentWatchName,
  liveArguments: {'target', 'cancel'},
  description:
      'Watch one future event. Use the corresponding agent, turn, tool '
      'or job reference from agent_read. Approval watches use the agent '
      'reference. Cancel by watch ID. Returns immediately.',
  parameters: {
    'type': 'object',
    'properties': {
      'event': {
        'type': 'string',
        'enum': [
          'turn_completed',
          'tool_completed',
          'job_completed',
          'agent_completed',
          'approval_requested',
        ],
      },
      'target': {
        'type': 'string',
        'description': 'Copy the ID inside brackets from agent_read.',
      },
      'cancel': {'type': 'string'},
    },
    'additionalProperties': false,
  },
  onProgress: 'Updating watch',
  onSuccess: 'Updated watch',
  onError: 'Could not update watch',
);

final ToolDefinitions voiceAgentToolDefinitions = ToolDefinitions([
  agentReadDefinition,
  agentMessageDefinition,
  agentWatchDefinition,
]);

/// What the primary agent may call to run its subagents and talk to them.
final ToolDefinitions primaryAgentToolDefinitions = ToolDefinitions([
  agentStartDefinition,
  agentEndDefinition,
  ...voiceAgentToolDefinitions.definitions,
  viewImageDefinition,
]);

/// What a subagent may call: it talks to other agents but starts none.
final ToolDefinitions subagentAgentToolDefinitions = ToolDefinitions([
  agentMessageDefinition,
  viewImageDefinition,
]);

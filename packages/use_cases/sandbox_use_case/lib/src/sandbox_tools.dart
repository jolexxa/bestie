import 'package:tool_protocol/tool_protocol.dart'
    show ToolDefinition, ToolDefinitions;

/// The tool name an agent calls to ask the user for write access to a
/// directory outside the sandbox's writable roots.
const String requestWriteAccessName = 'request_write_access';

/// The model-facing definition of the write-access tool — its name, schema,
/// and labels. No tool implements it; the use case answers it.
const ToolDefinition requestWriteAccessDefinition = ToolDefinition(
  name: requestWriteAccessName,
  description:
      'Ask the user to let your commands and edits write to a directory. '
      'If it is missing, approval also creates that directory. '
      'The sandbox only allows writes under the working directory, '
      'temp directories, and any granted directories. When an operation '
      'needs to write elsewhere, call this '
      'once for the narrowest directory that fixes it, say why in one '
      'sentence, and retry once it is granted. The user decides.',
  parameters: <String, Object?>{
    'type': 'object',
    'properties': <String, Object?>{
      'path': <String, Object?>{
        'type': 'string',
        'description':
            'The directory to write under. Absolute, or starting with "~" '
            'for the home directory.',
      },
      'reason': <String, Object?>{
        'type': 'string',
        'description':
            'One sentence for the user on what needs to write there.',
      },
    },
    'required': <String>['path', 'reason'],
  },
  onProgress: r'Asking to write to ${path}',
  onSuccess: r'Allowed writes to ${path}',
  onError: r'Refused writes to ${path}',
);

const requestReadAccessName = 'request_read_access';

const requestReadAccessDefinition = ToolDefinition(
  name: requestReadAccessName,
  description:
      'Request read and execute access to one existing file or an existing '
      'directory tree. Prefer a file when possible. Does not allow writes '
      'or override protected paths. Retry only after approval.',
  parameters: {
    'type': 'object',
    'properties': {
      'path': {'type': 'string', 'description': 'Existing file or directory.'},
      'reason': {'type': 'string', 'description': 'Why you need to read it.'},
    },
    'required': ['path', 'reason'],
  },
  onProgress: r'Asking to read ${path}',
  onSuccess: r'Allowed reads of ${path}',
  onError: r'Refused reads of ${path}',
);

/// The tools an agent uses to widen the sandbox.
final ToolDefinitions sandboxToolDefinitions = ToolDefinitions([
  requestWriteAccessDefinition,
  requestReadAccessDefinition,
]);

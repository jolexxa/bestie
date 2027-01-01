import 'package:engine_templates/src/stream/model_output.dart';
import 'package:engine_templates/src/stream/stream_chunk.dart';
import 'package:engine_templates/src/stream/stream_parser.dart';
import 'package:tool_protocol/tool_protocol.dart';

/// Routes Glimmer messages by recipient, starting after the assistant prefix.
final class MuseGlimmerStreamParser implements StreamParser {
  static const tags = ['<|start|>', '<|message|>', '<|eom|>', '<|eot|>'];
  int _counter = 0;

  @override
  StreamParserSession start({
    Set<String>? knownToolNames,
    bool answerPrefilled = false,
    bool reasoningPrefilled = false,
  }) =>
      _Session(answerPrefilled ? 'user' : null, () => 'glimmer_${++_counter}');
}

final class _Session implements StreamParserSession {
  _Session(this._recipient, this._nextId);

  final String Function() _nextId;
  final _buffer = StringBuffer();
  String? _recipient;
  String _pending = '';

  @override
  Iterable<ModelOutput> add(StreamChunk chunk) sync* {
    final text = _pending + chunk.text;
    var offset = 0;
    for (final match in _markers.allMatches(text)) {
      yield* _content(text.substring(offset, match.start));
      offset = match.end;
      if (match[0] == '<|message|>' && _recipient == null) {
        _recipient =
            _header.firstMatch(_buffer.toString().trim())?.group(1) ?? '';
        _buffer.clear();
      } else {
        yield* _endMessage();
      }
    }
    final last = text.lastIndexOf('<');
    _pending =
        last >= offset &&
            MuseGlimmerStreamParser.tags.any(
              (tag) => tag.startsWith(text.substring(last)),
            )
        ? text.substring(last)
        : '';
    yield* _content(text.substring(offset, text.length - _pending.length));
    if (chunk.tokenCountDelta > 0) {
      yield ModelTokensGenerated(chunk.tokenCountDelta);
    }
  }

  Iterable<ModelOutput> _content(String text) sync* {
    if (text.isEmpty) return;
    switch (_recipient) {
      case 'self':
        yield ModelReasoningDelta(text);
      case 'commentary' || 'user':
        yield ModelTextDelta(text);
      default:
        _buffer.write(text);
    }
  }

  Iterable<ModelOutput> _endMessage() sync* {
    final recipient = _recipient;
    if (recipient != null &&
        recipient != 'self' &&
        recipient != 'user' &&
        recipient != 'commentary') {
      yield _parseCall(recipient, _buffer.toString(), _nextId);
    }
    _recipient = null;
    _buffer.clear();
  }

  @override
  Iterable<ModelOutput> finish({String? endToken}) sync* {
    yield* _content(_pending);
    yield* _endMessage();
    yield const ModelStepFinished(ModelStopReason.stop);
  }
}

final _markers = RegExp(
  MuseGlimmerStreamParser.tags.map(RegExp.escape).join('|'),
);
final _header = RegExp(r'^(?:assistant\s+)?to=(.+)$');
final _invoke = RegExp(
  r'^\s*<atem:function_calls>\s*<atem:invoke name="([^"]+)">',
);
final _parameter = RegExp(
  r'\s*<atem:parameter name="([^"]+)">(.*?)</atem:parameter>',
  dotAll: true,
);
final _end = RegExp(r'\s*</atem:invoke>\s*</atem:function_calls>\s*$');

String _unescape(String attr) => attr
    .replaceAll('&lt;', '<')
    .replaceAll('&gt;', '>')
    .replaceAll('&quot;', '"')
    .replaceAll('&#39;', "'")
    .replaceAll('&amp;', '&');

ModelOutput _parseCall(String recipient, String raw, String Function() nextId) {
  final invalid = ModelToolCallUnparsed(rawText: raw, name: recipient);
  final invoke = _invoke.firstMatch(raw);
  if (invoke == null) return invalid;
  final name = _unescape(invoke.group(1)!);
  if (recipient != 'tool' && recipient != name) return invalid;
  final args = <String, Object?>{};
  var offset = invoke.end;
  while (true) {
    final match = _parameter.matchAsPrefix(raw, offset);
    if (match == null) break;
    final key = _unescape(match.group(1)!);
    if (args.containsKey(key)) return invalid;
    args[key] = match.group(2);
    offset = match.end;
  }
  if (_end.matchAsPrefix(raw, offset) == null) return invalid;
  return ModelToolCallOutput(
    ToolCallDefault(id: nextId(), name: name, arguments: args),
  );
}

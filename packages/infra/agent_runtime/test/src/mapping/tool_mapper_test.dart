import 'dart:io';

import 'package:agent_runtime/src/mapping/tool_mapper.dart';
import 'package:agent_runtime_protocol/agent_runtime_protocol.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:test/test.dart';

import '../../helpers.dart';

void main() {
  test('toCompletionTool keeps name, description and schema', () {
    final mapped = toCompletionTool(tool('echo'));

    expect(mapped.name, 'echo');
    expect(mapped.description, 'The echo tool');
    expect(mapped.parameters['type'], 'object');
  });

  test('toToolCall mints an id even when the provider sent one', () {
    const call = CompletionToolCall(
      id: 'call_1',
      name: 'echo',
      rawArguments: '{"text":"hi"}',
    );

    final mapped =
        (toToolCall(call, definitions: [tool('echo')], mint: () => 'minted')
                as VerifiedCall)
            .call;

    expect(mapped, isA<ToolCallDefault>());
    expect(mapped.id, 'minted');
    expect(mapped.name, 'echo');
    expect(mapped.arguments, {'text': 'hi'});
  });

  test('rejects missing identities without minting a call', () {
    const call = CompletionToolCall(id: '', name: 'echo', rawArguments: '{}');
    final result = toToolCall(
      call,
      definitions: [tool('echo')],
      mint: () => fail('minted'),
    );
    expect((result as InvalidCall).source, same(call));
  });

  test('rejects malformed schemas and external references without I/O', () {
    var clients = 0;
    HttpOverrides.runZoned(
      () {
        for (final schema in const <Map<String, Object?>>[
          {'type': 'invalid'},
          {r'$ref': 'https://example.invalid/tool-schema'},
          {
            'properties': {
              'text': {r'$ref': 'https://example.invalid/property'},
            },
          },
        ]) {
          const call = CompletionToolCall(
            id: '1',
            name: 'echo',
            rawArguments: '{"text":"hello"}',
          );
          final result = toToolCall(
            call,
            definitions: [tool('echo').copyWith(parameters: schema)],
            mint: () => fail('minted an unverified call'),
          );
          expect((result as InvalidCall).source, same(call));
        }
      },
      createHttpClient: (_) {
        clients++;
        throw StateError('Unexpected remote schema lookup');
      },
    );
    expect(clients, 0);
  });

  test('validates references within the supplied schema', () {
    final definition = tool('echo').copyWith(
      parameters: const {
        'definitions': {
          'message': {'type': 'string'},
        },
        'properties': {
          'text': {r'$ref': '#/definitions/message'},
        },
      },
    );
    ToolCallMapping check(String raw) => toToolCall(
      CompletionToolCall(id: '1', name: 'echo', rawArguments: raw),
      definitions: [definition],
      mint: () => 'minted',
    );
    expect(check('{"text":"hello"}'), isA<VerifiedCall>());
    expect(check('{"text":42}'), isA<InvalidCall>());
  });

  final numeric = tool('limit').copyWith(
    parameters: const {
      'type': 'object',
      'properties': {
        'limit': {'type': 'integer', 'minimum': 1},
        'strict': {'type': 'boolean'},
        'rate': {'type': 'number'},
      },
      'required': ['limit', 'strict'],
      'additionalProperties': false,
    },
  );
  ToolCallMapping map(String raw) => toToolCall(
    CompletionToolCall(id: '1', name: 'limit', rawArguments: raw),
    definitions: [numeric],
    mint: () => 'minted',
  );
  test('coerces XML values before validating the exact invocation', () {
    final result = map('{"limit":"3","strict":"false"}') as VerifiedCall;
    expect(result.call.arguments, {'limit': 3, 'strict': false});
    expect(result.call.arguments.clear, throwsUnsupportedError);
  });

  test('rejects malformed arguments and schema violations with evidence', () {
    for (final raw in [
      '{"limit":"3"',
      '[]',
      '{}',
      '{"limit":"0","strict":"false"}',
      '{"limit":"5","strict":"no"}',
      '{"limit":"5","strict":"true","extra":1}',
      '{"limit":"5","strict":"true","rate":"Infinity"}',
      '{"limit":"5","strict":"true","rate":1e999}',
    ]) {
      expect((map(raw) as InvalidCall).source.rawArguments, raw);
    }
  });
}

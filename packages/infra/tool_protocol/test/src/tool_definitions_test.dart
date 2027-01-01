import 'package:test/test.dart';
import 'package:tool_protocol/tool_protocol.dart';

const _search = ToolDefinition(
  name: 'search',
  description: 'Searches things.',
  parameters: {},
  onProgress: 'Running',
  onSuccess: 'Ran',
  onError: 'Failed',
);

const _spawn = ToolDefinition(
  name: 'spawn',
  description: 'Fulfilled by a route.',
  parameters: {},
  onProgress: 'Spawning',
  onSuccess: 'Spawned',
  onError: 'Failed',
);

void main() {
  test('only the historical copy loses live values', () {
    final tool = _search.copyWith(liveArguments: {'cursor'});
    final restored = ToolDefinitionMapper.fromJson(tool.toJson());
    const input = {'cursor': 'scoped', 'query': 'hello'};
    for (final call in const <ToolCall>[
      ToolCallDefault(id: '1', name: 'search', arguments: input),
      ToolCallReasoning(id: '2', name: 'search', arguments: input),
    ]) {
      final saved = restored.historical(call);
      expect(saved.id, call.id);
      expect(saved.runtimeType, call.runtimeType);
      expect(saved.arguments, {'cursor': '[expired]', 'query': 'hello'});
      expect(call.arguments, input);
      expect(_search.historical(call), same(call));
    }
  });

  test('filters the advertised list and lookup together', () {
    final image = _search.copyWith(requirements: {ToolRequirement.imageInput});
    final catalog = ToolDefinitions([image, _spawn]);
    final text = catalog.availableTo(supportsImages: false);
    expect(text.definitions, [_spawn]);
    expect(text.definitionFor(image.name), isNull);
    expect(catalog.availableTo(supportsImages: true).definitions, [
      image,
      _spawn,
    ]);
  });
  group('ToolDefinitions', () {
    test('offers every definition it was given, in order', () {
      final offered = ToolDefinitions([_search, _spawn]);

      expect(offered.definitions, [_search, _spawn]);
    });

    test('finds a definition by name', () {
      final offered = ToolDefinitions([_search, _spawn]);

      expect(offered.definitionFor('spawn'), _spawn);
    });

    test('has nothing to say about a name it was not given', () {
      final offered = ToolDefinitions([_search]);

      expect(offered.definitionFor('spawn'), isNull);
    });

    test('offers nothing by default', () {
      expect(ToolDefinitions().definitions, isEmpty);
      expect(ToolDefinitions().definitionFor('search'), isNull);
    });

    test('cannot be added to after the fact', () {
      final offered = ToolDefinitions([_search]);

      expect(() => offered.definitions.add(_spawn), throwsUnsupportedError);
    });
  });
}

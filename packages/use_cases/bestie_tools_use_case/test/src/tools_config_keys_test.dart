import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:config_protocol/config_protocol.dart';
import 'package:files_data_source/files_data_source.dart';
import 'package:test/test.dart';

void main() {
  final keys = ToolsConfigKeys.defaults();

  test('keys default to the shipped concurrency and cache size', () {
    expect(keys.concurrentTools.id, 'tools.concurrent');
    expect(keys.concurrentTools.defaultValue(), defaultConcurrentTools);
    expect(keys.toolCacheChars.id, 'tools.cache_characters');
    expect(keys.toolCacheChars.defaultValue(), defaultToolCacheChars);
  });

  test('holds the concurrency to its range', () {
    final field = keys.concurrentTools.field as NumericField<int>;

    expect(field.min, minConcurrentTools);
    expect(field.max, maxConcurrentTools);
  });

  test('the inspector history key defaults to the shipped count', () {
    final key = keys.inspectorHistory;
    final field = key.field as NumericField<int>;

    expect(key.id, 'tools.inspector_history');
    expect(key.defaultValue(), defaultInspectorHistory);
    expect(field.label, 'Inspector History');
    expect(field.validateValue(defaultInspectorHistory), const Valid());
    expect(field.validateValue(0), const Valid());
    expect(field.validateValue(-1), isA<Invalid>());
  });

  test('keeps the cache size within what the store can hold', () {
    final field = keys.toolCacheChars.field as NumericField<int>;

    expect(field.validateValue(defaultToolCacheChars), const Valid());
    expect(field.validateValue(0), isA<Invalid>());
  });
}

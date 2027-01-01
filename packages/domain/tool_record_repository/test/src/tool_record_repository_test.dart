import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:tool_output_store/tool_output_store.dart';
import 'package:tool_record_repository/tool_record_repository.dart';

class _MockToolOutputStore extends Mock implements ToolOutputStore {}

void main() {
  late _MockToolOutputStore outputs;
  late ToolRecordRepository repository;

  setUp(() {
    outputs = _MockToolOutputStore();
    repository = ToolRecordRepository(outputs: outputs);
  });

  test('measures a record through the store', () async {
    when(() => outputs.sizeOf('/out/call-1')).thenAnswer((_) async => 12);

    expect(await repository.sizeOf('/out/call-1'), 12);
  });

  test('reads a record through the store', () async {
    when(
      () => outputs.textOf('/out/call-1', readableBytes: 12),
    ).thenAnswer((_) async => 'twelve bytes');

    expect(
      await repository.textOf('/out/call-1', readableBytes: 12),
      'twelve bytes',
    );
  });
}

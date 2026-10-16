import 'dart:async';

import 'package:bestie_chat_view/src/view/details/state/tool_record_cubit.dart';
import 'package:bestie_chat_view/src/view/details/state/tool_record_output.dart';
import 'package:bestie_chat_view/src/view/details/state/tool_record_state.dart';
import 'package:bestie_tools_use_case/bestie_tools_use_case.dart';
import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';

class _MockToolsUseCase extends Mock implements ToolsUseCase {}

void main() {
  late _MockToolsUseCase tools;
  late StreamController<ToolRecordAttachment> attachments;
  late ToolRecordLogic logic;

  setUp(() {
    tools = _MockToolsUseCase();
    attachments = StreamController<ToolRecordAttachment>.broadcast();
    when(
      () => tools.watchRecord('tc1', agentId: 'primary'),
    ).thenAnswer((_) => attachments.stream);
    logic = ToolRecordLogic(
      tools: tools,
      toolCallId: 'tc1',
      agentId: 'primary',
    );
  });

  tearDown(() async {
    logic.stop();
    await attachments.close();
  });

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('holds nothing until the call has something to show', () {
    expect(logic.start(), isA<ToolRecordEmpty>());
  });

  test('draws the record once it is in memory', () async {
    logic.start();

    attachments.add(const ToolRecordReady('hello'));
    await settle();

    final state = logic.value;
    expect(state, isA<ToolRecordAttached>());
    expect((state as ToolRecordAttached).text, 'hello');
  });

  test('says how much is on its way while the record is read', () async {
    logic.start();

    attachments.add(const ToolRecordReading(bytes: 12));
    await settle();

    expect(logic.value, isA<ToolRecordPending>());
    expect((logic.value as ToolRecordPending).bytes, 12);
  });

  test('a record that grows while it is read repaints', () async {
    logic.start();
    attachments.add(const ToolRecordReading(bytes: 12));
    await settle();

    final binding = logic.bind();
    var changes = 0;
    binding.onOutput<RecordChanged>((_) => changes++);

    attachments.add(const ToolRecordReading(bytes: 12));
    await settle();
    expect(changes, 0);

    attachments.add(const ToolRecordReading(bytes: 24));
    await settle();
    expect(changes, 1);
    expect((logic.value as ToolRecordPending).bytes, 24);
    binding.dispose();
  });

  test('moves from reading to the text it read', () async {
    logic.start();
    attachments.add(const ToolRecordReading(bytes: 12));
    await settle();

    attachments.add(const ToolRecordReady('done'));
    await settle();

    expect((logic.value as ToolRecordAttached).text, 'done');
  });

  test('holds nothing for a call that left no record', () async {
    logic.start();
    attachments.add(const ToolRecordReady('gone'));
    await settle();

    attachments.add(const ToolRecordNone());
    await settle();

    expect(logic.value, isA<ToolRecordEmpty>());
  });

  test('republishing the same text changes nothing', () async {
    logic.start();
    attachments.add(const ToolRecordReady('same'));
    await settle();

    final binding = logic.bind();
    var changes = 0;
    binding.onOutput<RecordChanged>((_) => changes++);

    attachments.add(const ToolRecordReady('same'));
    await settle();

    expect(changes, 0);
    binding.dispose();
  });

  test('stops following once stopped', () async {
    logic.start();
    final binding = logic.bind();
    var changes = 0;
    binding.onOutput<RecordChanged>((_) => changes++);

    logic.stop();
    attachments.add(const ToolRecordReady('late'));
    await settle();

    expect(changes, 0);
    binding.dispose();
  });
}

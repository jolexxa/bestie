import 'package:built_in_server_client/src/bestie_server_dialect.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:test/test.dart';

const _primary = AgentIdentity(
  id: 'primary:1',
  kind: AgentIdentityKind.primary,
);

CompletionRequest _asking(
  CompletionReasoning reasoning, {
  AgentIdentity? agent = _primary,
}) => CompletionRequest(
  model: 'm',
  messages: const [],
  reasoning: reasoning,
  agent: agent,
);

const Map<String, Object?> _streamed = {
  bestieReturnProgressField: true,
  bestieTimingsPerTokenField: true,
};

void main() {
  final dialect = BestieServerDialect();

  test('a measured admission refusal carries demand and current limit', () {
    final fields = dialect
        .extensionsFor(
          const CompletionRequest(
            model: 'm',
            messages: [],
            compactionRatio: 0.8,
          ),
        )
        .body;
    expect(fields[bestieCompactionRatioField], 0.8);
    expect(dialect.decodeError({}, 'other'), isNull);
    final error = dialect.decodeError({
      'error': {'code': 'context_length_exceeded'},
      bestiePromptTokensField: 80,
      bestieEffectiveLimitField: 100,
    }, 'compact')!;
    final invalid = dialect.decodeError({
      'error': {'code': 'prompt_unreadable'},
      bestieImageIndexField: 1,
      bestieImageIssueField: 'invalid',
    }, 'bad image')!;
    expect(invalid.image, const ImageRejection(1, ImageRejectionKind.invalid));
    expect(invalid.promptTokens, isNull);
    expect(error.kind, CompletionFailureKind.contextLengthExceeded);
    expect(error.promptTokens, 80);
    expect(error.effectiveLimit, 100);
  });

  test('asks for prefill progress and per-chunk timings every time', () {
    for (final reasoning in [
      const CompletionReasoningDefault(),
      const CompletionReasoningEnabled(),
      const CompletionReasoningDisabled(),
      const CompletionReasoningEffort(CompletionEffort.low),
    ]) {
      expect(
        dialect.extensionsFor(_asking(reasoning)).body,
        containsPair(bestieReturnProgressField, true),
        reason: '$reasoning',
      );
      expect(
        dialect.extensionsFor(_asking(reasoning)).body,
        containsPair(bestieTimingsPerTokenField, true),
        reason: '$reasoning',
      );
    }
  });

  test('names the agent on every completion', () {
    for (final reasoning in [
      const CompletionReasoningDefault(),
      const CompletionReasoningEnabled(),
      const CompletionReasoningDisabled(),
      const CompletionReasoningEffort(CompletionEffort.low),
    ]) {
      expect(
        dialect.extensionsFor(_asking(reasoning)).headers,
        {bestieAgentHeader: 'primary:1'},
        reason: '$reasoning',
      );
    }
  });

  test('sends no agent header for an anonymous completion', () {
    final extensions = dialect.extensionsFor(
      _asking(const CompletionReasoningDefault(), agent: null),
    );

    expect(extensions.headers, isEmpty);
  });

  test('toggles thinking through the chat template', () {
    expect(
      dialect.extensionsFor(_asking(const CompletionReasoningEnabled())).body,
      {
        ..._streamed,
        bestieChatTemplateKwargsField: {bestieEnableThinkingKey: true},
      },
    );
    expect(
      dialect.extensionsFor(_asking(const CompletionReasoningDisabled())).body,
      {
        ..._streamed,
        bestieChatTemplateKwargsField: {bestieEnableThinkingKey: false},
      },
    );
  });

  test('asks for every effort by name through reasoning_effort', () {
    for (final effort in CompletionEffort.values) {
      final extensions = dialect.extensionsFor(
        _asking(CompletionReasoningEffort(effort)),
      );

      expect(extensions.body, {..._streamed, 'reasoning_effort': effort.name});
    }
  });

  test('says nothing about reasoning by default', () {
    final extensions = dialect.extensionsFor(
      _asking(const CompletionReasoningDefault()),
    );

    expect(extensions.body, _streamed);
  });
}

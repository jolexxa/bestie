import 'package:engine_templates/engine_templates.dart';
import 'package:test/test.dart';

void main() {
  group('ModelProfiles', () {
    test('only image formatters accept a projector', () {
      for (final id in ModelProfileId.values) {
        expect(
          id.supportsImagePrompts,
          ModelProfiles.profileFor(id).formatter is ImagePromptFormatter,
          reason: id.name,
        );
      }
    });

    test('profileFor returns qwen3 profile', () {
      final profile = ModelProfiles.profileFor(ModelProfileId.qwen3);

      expect(profile, same(ModelProfiles.qwen3));
    });

    test('profileFor returns qwen35 profile', () {
      final profile = ModelProfiles.profileFor(ModelProfileId.qwen35);

      expect(profile, same(ModelProfiles.qwen35));
      expect(profile.formatter, isA<Qwen35PromptFormatter>());
    });

    test('qwen35 uses XmlToolCallExtractor with think and function tags', () {
      final parser = ModelProfiles.qwen35StreamParser;
      expect(parser, isNotNull);

      final profile = ModelProfiles.qwen35;
      expect(profile.streamParser, same(parser));
      expect(profile.tags, contains('<think>'));
      expect(profile.tags, contains('</think>'));
      expect(profile.tags, contains('<tool_call>'));
      expect(profile.tags, contains('</tool_call>'));
      expect(profile.tags, contains('<function='));
      expect(profile.tags, contains('</function>'));
    });

    test('profileFor returns qwen4exp profile with XML tools and thinking', () {
      final profile = ModelProfiles.profileFor(ModelProfileId.qwen4exp);

      expect(profile, same(ModelProfiles.qwen4exp));
      expect(profile.formatter, isA<Qwen4ExpPromptFormatter>());
      expect(profile.streamParser, same(ModelProfiles.qwen35StreamParser));
      expect(profile.tags, containsAll(['<think>', '<function=']));
    });

    test('qwen4exp parses a prefilled thought and streamed XML tool call', () {
      final session = ModelProfiles.qwen4exp.streamParser.start(
        knownToolNames: {'search'},
        reasoningPrefilled: true,
      );
      final outputs = <ModelOutput>[
        for (final chunk in const [
          StreamChunk(text: 'Plan.</think>Searching.', tokenCountDelta: 0),
          StreamChunk(
            text:
                '<tool_call>\n<function=search>\n<parameter=query>\n'
                'cows\n</parameter>\n</function>\n</tool_call>',
            tokenCountDelta: 0,
          ),
        ])
          ...session.add(chunk),
        ...session.finish(),
      ];

      expect(
        outputs.whereType<ModelReasoningDelta>().map((delta) => delta.text),
        ['Plan.'],
      );
      expect(
        outputs.whereType<ModelTextDelta>().map((delta) => delta.text),
        ['Searching.'],
      );
      final call = outputs.whereType<ModelToolCallOutput>().single.call;
      expect(call.name, 'search');
      expect(call.arguments, {'query': 'cows'});
    });

    test('profileFor returns qwen25 profile', () {
      final profile = ModelProfiles.profileFor(ModelProfileId.qwen25);

      expect(profile, same(ModelProfiles.qwen25));
    });

    test('profileFor returns qwen3Coder profile', () {
      final profile = ModelProfiles.profileFor(ModelProfileId.qwen3Coder);

      expect(profile, same(ModelProfiles.qwen3Coder));
    });

    test('qwen3Coder uses XmlToolCallExtractor stream parser', () {
      final parser = ModelProfiles.qwen3CoderStreamParser;
      expect(parser, isNotNull);

      final profile = ModelProfiles.qwen3Coder;
      expect(profile.streamParser, same(parser));
      expect(profile.tags, isNotEmpty);
    });

    test('profileFor returns gptOss profile', () {
      final profile = ModelProfiles.profileFor(ModelProfileId.gptOss);

      expect(profile, same(ModelProfiles.gptOss));
      expect(profile.formatter, isA<HarmonyPromptFormatter>());
    });

    test('profileFor returns gemma4 profile', () {
      final profile = ModelProfiles.profileFor(ModelProfileId.gemma4);

      expect(profile, same(ModelProfiles.gemma4));
      expect(profile.formatter, isA<Gemma4PromptFormatter>());
    });

    test('gemma4 uses GemmaToolCallExtractor stream parser', () {
      final parser = ModelProfiles.gemma4StreamParser;
      expect(parser, isNotNull);

      final profile = ModelProfiles.gemma4;
      expect(profile.streamParser, same(parser));
      expect(profile.tags, isNotEmpty);
      expect(profile.tags, contains('<|tool_call>'));
      expect(profile.tags, contains('<tool_call|>'));
    });

    test('profileFor returns glm4 profile', () {
      final profile = ModelProfiles.profileFor(ModelProfileId.glm4);

      expect(profile, same(ModelProfiles.glm4));
      expect(profile.formatter, isA<GlmPromptFormatter>());
    });

    test('glm4 uses GlmToolCallExtractor stream parser', () {
      final parser = ModelProfiles.glm4StreamParser;
      expect(parser, isNotNull);

      final profile = ModelProfiles.glm4;
      expect(profile.streamParser, same(parser));
      expect(profile.tags, isNotEmpty);
      expect(profile.tags, contains('<tool_call>'));
      expect(profile.tags, contains('</tool_call>'));
      expect(profile.tags, contains('<think>'));
      expect(profile.tags, contains('</think>'));
    });
  });
}

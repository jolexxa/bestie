import 'dart:convert';
import 'dart:isolate';

import 'package:built_in_server_client/src/built_in_server_client.dart';
import 'package:completion_openai/completion_openai.dart';
import 'package:completion_protocol/completion_protocol.dart';
import 'package:intentions/intentions.dart';
import 'package:local_server_protocol/local_server_protocol.dart';

/// The local bestie server: the agent identity on every completion so each
/// agent keeps its own cached prefix, thinking toggled through the chat
/// template, effort through the base protocol, and prefill progress and
/// per-chunk timings streamed back.
@PartOf(BuiltInServerClient)
final class BestieServerDialect
    implements OpenAiDialect, OpenAiErrorDialect, OpenAiImageDialect {
  BestieServerDialect({this.ready});

  final ModelReady? ready;
  int _encoding = 0;

  static const _standard = StandardOpenAiDialect();

  static const Map<String, Object?> _streamed = {
    bestieReturnProgressField: true,
    bestieTimingsPerTokenField: true,
  };

  @override
  OpenAiExtensions extensionsFor(CompletionRequest request) => OpenAiExtensions(
    headers: {
      bestieAgentHeader: ?request.agent?.id,
      if (ready case final load? when load.supportsImages && request.hasImages)
        bestieImageHeader: load.identity.imageLoadTag,
    },
    body: {
      bestieCompactionRatioField: ?request.compactionRatio,
      ..._streamed,
      ..._reasoning(request),
    },
  );

  @override
  Future<OpenAiImageResult> encodeImages(
    CompletionRequest request,
    Map<String, Object?> fields,
  ) async {
    final load = ready;
    if (load == null ||
        !load.supportsImages ||
        load.localId != request.model ||
        request.agent == null) {
      return _invalid('Images require an agent on the loaded vision model.');
    }
    if (_encoding >= 2) {
      return const OpenAiImageRejected(
        CompletionFailure(
          kind: CompletionFailureKind.server,
          message: 'Image encoding is busy. Retry shortly.',
        ),
      );
    }
    final budget = PromptImageBudget();
    for (final message
        in request.messages.whereType<CompletionContentMessage>()) {
      for (final image in message.parts.whereType<PromptImage>()) {
        if (!budget.reserveBytes(image.bytes.length)) {
          return _invalid(PromptImageBudget.exceeded);
        }
      }
    }
    _encoding++;
    try {
      return await Isolate.run(() => _encode(request.messages, fields));
    } finally {
      _encoding--;
    }
  }

  static OpenAiImageRejected _invalid(String message) => OpenAiImageRejected(
    CompletionFailure(kind: CompletionFailureKind.badRequest, message: message),
  );

  static OpenAiImageResult _encode(
    List<CompletionMessage> messages,
    Map<String, Object?> fields,
  ) {
    final codec = ImageContentCodec();
    final encoded = <Map<String, Object?>>[];
    for (final message in messages) {
      if (message is! CompletionContentMessage || !message.hasImages) {
        encoded.add(OpenAiChatBody.textMessage(message));
        continue;
      }
      final parts = <Map<String, String>>[];
      for (final part in message.parts) {
        switch (part) {
          case PromptText(:final text):
            parts.add({'type': 'text', 'text': text});
          case PromptImage():
            switch (codec.encode(part)) {
              case ImagePartAccepted(:final value):
                parts.add(value);
              case ImagePartRejected(:final reason):
                return _invalid(reason);
            }
        }
      }
      encoded.add({
        if (message is CompletionToolResultMessage) ...{
          'role': 'tool',
          'name': message.name,
          'tool_call_id': message.toolCallId,
        } else
          'role': 'user',
        'content': parts,
      });
    }
    final bytes = utf8.encode(jsonEncode({...fields, 'messages': encoded}));
    if (bytes.length > maxChatBodyBytes) {
      return _invalid('The image request exceeds 32 MiB.');
    }
    return OpenAiImageBody(bytes);
  }

  @override
  CompletionFailure? decodeError(Map<String, Object?> body, String message) =>
      switch (body) {
        {
          'error': {'code': 'prompt_unreadable'},
          bestieImageIndexField: final int index,
          bestieImageIssueField: final String issue,
        }
            when index >= 0 &&
                ImageRejectionKind.values.asNameMap().containsKey(issue) =>
          CompletionFailure(
            kind: CompletionFailureKind.badRequest,
            message: message,
            image: ImageRejection(
              index,
              ImageRejectionKind.values.byName(issue),
            ),
          ),
        {
          'error': {'code': 'context_length_exceeded'},
          bestiePromptTokensField: final int tokens,
          bestieEffectiveLimitField: final int limit,
        } =>
          CompletionFailure(
            kind: CompletionFailureKind.contextLengthExceeded,
            message: message,
            promptTokens: tokens,
            effectiveLimit: limit,
          ),
        _ => null,
      };

  static Map<String, Object?> _reasoning(CompletionRequest request) =>
      switch (request.reasoning) {
        CompletionReasoningDefault() => const {},
        CompletionReasoningDisabled() => _thinking(enabled: false),
        CompletionReasoningEnabled() => _thinking(enabled: true),
        CompletionReasoningEffort() => _standard.extensionsFor(request).body,
      };

  static Map<String, Object?> _thinking({required bool enabled}) => {
    bestieChatTemplateKwargsField: {bestieEnableThinkingKey: enabled},
  };
}

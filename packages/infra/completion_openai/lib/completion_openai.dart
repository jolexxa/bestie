/// A completion_protocol client for OpenAI-compatible servers.
library;

export 'src/open_ai_chat_body.dart' show OpenAiChatBody;
export 'src/open_ai_completion_client.dart' show OpenAiCompletionClient;
export 'src/open_ai_dialect.dart'
    show
        OpenAiDialect,
        OpenAiErrorDialect,
        OpenAiExtensions,
        OpenAiImageBody,
        OpenAiImageDialect,
        OpenAiImageRejected,
        OpenAiImageResult,
        StandardOpenAiDialect;

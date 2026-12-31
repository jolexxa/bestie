import 'package:speech_repository/speech_repository.dart';

/// User-facing copy for the chat feature.
///
/// Single home for every string the chat surface shows the user. If you're
/// hunting for a piece of text shown in chat, this is the only place to look —
/// `ChatLogic` and friends pull every phrase from here so wording changes
/// land in exactly one diff.
abstract final class ChatStrings {
  /// System message shown when no hosted provider is configured yet.
  static const String providerUnconfigured =
      'No provider configured. Add an OpenRouter or Fireworks AI API key, '
      'or a custom endpoint URL, in config (Ctrl+O) to start chatting.';

  /// System message shown after a saved conversation replaces the current
  /// one.
  static const String conversationLoaded = 'Conversation loaded.';

  /// System message shown when a loaded conversation began somewhere other
  /// than where the app is running now.
  static String workingDirectoryChanged(String from, String to) =>
      'This conversation started in $from; tools now run in $to.';

  static const textCall =
      '**Text-only call started.** No audio devices are in use.';
  static const microphoneBlocked =
      '**Mic blocked.** Allow microphone access for your terminal or editor, '
      'then choose **Retry voice audio** in the command palette.';
  static const audioUnavailable =
      '**Audio unavailable.** You can still type or retry voice audio.';

  static String audioConnected(
    String title,
    SpeechOpened audio,
    String voice, {
    required bool muted,
  }) {
    final mic = _endpoint(audio.inputName);
    final output = _endpoint(audio.outputName);
    final mode = switch (audio.handsFree) {
      false => 'Echo cancellation is unavailable. Press F8 to talk once.',
      true when muted =>
        'Sonora AEC3 echo cancellation is active. '
            'Press F8 to unmute.',
      true => 'Hands-free with Sonora AEC3 echo cancellation.',
    };
    return '**$title** · Mic $mic · Output $output  \n'
        'Nemotron 0.6B recognizes speech and Phonon 31M speaks as $voice. '
        'Both run on your CPU.  \n'
        '$mode';
  }

  /// Keep a driver-supplied label inside one literal Markdown span.
  static String _endpoint(String? name) {
    if (name == null) return 'system default';
    final label = name.replaceAll('`', '’');
    const limit = 48;
    final short = label.runes.length <= limit
        ? label
        : '${String.fromCharCodes(label.runes.take(limit - 1))}…';
    return '`$short`';
  }
}

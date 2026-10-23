import 'package:app_use_case/app_use_case.dart';
import 'package:bestie_ui/bestie_ui.dart';

/// Ctrl+E, which steps the reasoning effort.
const String effortKey = 'Ctrl+E';

/// Tab from the chat, which hands the keys to the inspector.
const KeyHint inspectorFocusHint = KeyHint('Tab', 'Inspector');

/// Tab from the workspace, which hands the keys back to the chat.
const KeyHint chatFocusHint = KeyHint('Tab', 'Chat');

/// The status bar's word on where Tab sends the keys.
extension KeyFocusHints on KeyFocus {
  /// What Tab does from here, or null where a terminal types it.
  KeyHint? get tabHint => switch (this) {
    KeyFocus.chat => inspectorFocusHint,
    KeyFocus.workspace => chatFocusHint,
    KeyFocus.terminal => null,
  };
}

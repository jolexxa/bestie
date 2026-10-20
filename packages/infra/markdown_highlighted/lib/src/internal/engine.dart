import 'package:pl_detection/pl_detection.dart';
import 'package:val_highlight/languages/all.dart';
import 'package:val_highlight/val_highlight.dart';

/// Every grammar the package ships, by name, alias and file extension.
final LanguageRegistry languages = allLanguagesRegistry();

/// The highlighter, resolving fenced languages through [languages].
final Highlighter highlighter = Highlighter(registry: languages);

/// Guesses the grammar of code that names none.
final Detector detector = Detector(detectableLanguages);

import 'package:val_highlight/languages/all.dart';
import 'package:val_highlight/val_highlight.dart';

/// Every grammar val_highlight ships, Dart carrying the signatures its
/// published grammar lacks.
final List<Grammar> detectableLanguages = [
  for (final grammar in allLanguages)
    if (grammar == dartLanguage) _dartWithSignatures else grammar,
];

final Grammar _dartWithSignatures = Grammar(
  name: dartLanguage.name,
  rules: dartLanguage.rules,
  aliases: dartLanguage.aliases,
  fileExtensions: dartLanguage.fileExtensions,
  fileNames: dartLanguage.fileNames,
  repository: dartLanguage.repository,
  caseInsensitive: dartLanguage.caseInsensitive,
  unicode: dartLanguage.unicode,
  shebangs: dartLanguage.shebangs,
  restartLine: dartLanguage.restartLine,
  editing: dartLanguage.editing,
  signatures: const [
    r"^import 'dart:\w+';",
    "^import 'package:[^']+';",
    r'^\s*@override\b',
    r'\bFuture<[^>]*>',
    r'\b(?:required|late)\s+(?:final\s+)?\w+',
    r"^part (?:of \w|')",
  ],
);

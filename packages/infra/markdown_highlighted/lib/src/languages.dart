import 'package:markdown_highlighted/src/internal/engine.dart';

/// The grammar name for [path], by its whole file name such as `Dockerfile`
/// or its extension such as `main.dart`, or null when nothing matches.
String? inferLanguageFromPath(String? path) =>
    path == null ? null : languages.forFileName(path)?.name;

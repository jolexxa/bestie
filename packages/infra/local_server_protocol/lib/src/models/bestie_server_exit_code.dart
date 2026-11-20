/// The exit codes bestie's server ends with when its engine cannot start,
/// beside the codes every server ends with.
enum BestieServerExitCode {
  /// The engine could not start, or was lost while serving.
  engineFailed(70, 'lost its engine'),

  librariesMissing(72, 'could not find its llama.cpp libraries');

  const BestieServerExitCode(this.code, this.meaning);

  final int code;

  /// What the server did, said of it: "the server [meaning]".
  final String meaning;

  /// The exit named by [code], or null when the engine never ends with it.
  static BestieServerExitCode? of(int code) {
    for (final exit in values) {
      if (exit.code == code) return exit;
    }
    return null;
  }
}

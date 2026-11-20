/// The process exit codes every server can end with, so a client that only
/// has the code can still say what happened. A server's own reasons for not
/// starting use other codes.
enum ServerExitCode {
  /// The server stopped the way servers stop.
  stopped(0, 'exited'),

  bindFailed(69, 'could not listen on loopback'),

  lockFailed(73, 'could not open its lock file'),

  /// Another server already holds the lock.
  alreadyRunning(75, 'found another server running');

  const ServerExitCode(this.code, this.meaning);

  final int code;

  /// What the server did, said of it: "the server [meaning]".
  final String meaning;

  /// The exit named by [code], or null when no server ends with it.
  static ServerExitCode? of(int code) {
    for (final exit in values) {
      if (exit.code == code) return exit;
    }
    return null;
  }
}

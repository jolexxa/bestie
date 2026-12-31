import 'package:dart_mappable/dart_mappable.dart';

part 'sandbox_spec.mapper.dart';

/// System paths shared by the POSIX backends.
const List<String> _commonRoots = [
  '/usr',
  '/bin',
  '/sbin',
  '/dev',
  '/var',
  '/etc',
  '/opt',
];

/// System trees for confined macOS processes.
const List<String> macOSSystemReadRoots = [
  ..._commonRoots,
  '/System',
  '/Library',
  '/private',
];

/// Linux libraries and system utilities, excluding host process information.
const List<String> linuxSystemReadRoots = [..._commonRoots, '/lib', '/lib64'];

/// How much of the network a confined process may reach.
@MappableEnum()
enum NetworkTier {
  /// No network at all.
  none,

  /// Loopback (localhost access) only.
  local,

  /// Unrestricted.
  all,
}

/// What a caller asks a sandbox to confine.
///
/// Reads are broad minus [deniedReads]; writes are narrow and allow-listed.
@MappableClass()
class SandboxSpec with SandboxSpecMappable {
  /// Confines a process to [workspaceRoot] plus whatever else is named here.
  const SandboxSpec({
    required this.workspaceRoot,
    this.readableRoots = const [],
    this.fileGrants = const {},
    this.directoryGrants = const {},
    this.deniedReads = const [],
    this.writableRoots = const [],
    this.network = NetworkTier.all,
  });

  /// The directory the confined process works in.
  final String workspaceRoot;

  /// Trees the process may read.
  final List<String> readableRoots;

  /// Additional canonical read grants keyed by path with the verified identity.
  final Map<String, String> fileGrants;

  /// Recursive grants keyed by canonical directory with its identity.
  final Map<String, String> directoryGrants;

  /// Adds verified reads without granting writes.
  SandboxSpec withReads({
    required Map<String, String> files,
    required Map<String, String> directories,
  }) => copyWith(
    fileGrants: {...fileGrants, ...files},
    directoryGrants: {...directoryGrants, ...directories},
  );

  /// Carve-outs of [readableRoots] it may not, as paths or globs.
  final List<String> deniedReads;

  /// Trees the process may write.
  final List<String> writableRoots;

  /// The network tier requested.
  final NetworkTier network;

  /// A write grant also lets the process read the directory.
  SandboxSpec withWriteGrants(Iterable<String> directories) =>
      directories.isEmpty
      ? this
      : copyWith(
          writableRoots: [...writableRoots, ...directories],
          readableRoots: [...readableRoots, ...directories],
        );
}

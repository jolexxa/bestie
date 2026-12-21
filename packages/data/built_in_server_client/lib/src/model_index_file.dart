import 'package:built_in_server_client/src/built_in_server_client.dart';
import 'package:file/file.dart';
import 'package:intentions/intentions.dart';
import 'package:local_server_protocol/local_server_protocol.dart';

/// The model index the app keeps and the server loads models from. Reading
/// it needs no server, so listing models never starts one.
@PartOf(BuiltInServerClient)
final class ModelIndexFile {
  ModelIndexFile({
    required FileSystem fileSystem,
    required String path,
    Stream<IndexPublicationResult>? publications,
  }) : _fileSystem = fileSystem,
       _path = path,
       _publications = publications;

  final Stream<IndexPublicationResult>? _publications;

  final FileSystem _fileSystem;
  final String _path;

  /// The entries this version can load; none before the index exists.
  Future<IndexPublicationResult> read() async {
    if (_publications case final publications?) {
      return switch (await publications.firstWhere(
        (_) => true,
        orElse: () => const IndexPublicationFailed('The model library closed.'),
      )) {
        final IndexPublished published => published,
        IndexPublicationFailed(:final reason) => IndexPublicationFailed(
          'Could not publish the model index. $reason',
        ),
      };
    }
    final file = _fileSystem.file(_path);
    if (!file.existsSync()) {
      return const IndexPublished(
        ModelIndex(version: ModelIndex.currentVersion, models: []),
      );
    }
    try {
      return switch (ModelIndex.decode(await file.readAsString())) {
        ModelIndexDecoded(:final index) => IndexPublished(index),
        ModelIndexUndecodable(:final message) => IndexPublicationFailed(
          'The model index is damaged: $message',
        ),
      };
    } on FileSystemException catch (error) {
      return IndexPublicationFailed(
        "The model index can't be read: ${error.message}",
      );
    }
  }
}

import 'dart:async';

import 'package:file/file.dart';
import 'package:file/local.dart';
import 'package:hugging_face_client/hugging_face_client.dart';
import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/index_publisher.dart';
import 'package:local_models_repository/src/models/library_results.dart';
import 'package:local_models_repository/src/models/local_model.dart';
import 'package:local_models_repository/src/models/model_downloads.dart';
import 'package:local_models_repository/src/models/model_library.dart';
import 'package:local_models_repository/src/models/model_source.dart';
import 'package:local_models_repository/src/models/preferences.dart';
import 'package:local_models_repository/src/models/repo_resolution.dart';
import 'package:local_models_repository/src/models/repo_search.dart';
import 'package:local_models_repository/src/projector_matcher.dart';
import 'package:local_models_repository/src/repo_resolver.dart';
import 'package:local_models_repository/src/scan/model_scanner.dart';
import 'package:local_models_repository/src/scan/scan_input.dart';
import 'package:local_models_repository/src/scan/scan_logic.dart';
import 'package:local_models_repository/src/scan/scan_output.dart';
import 'package:local_models_repository/src/search/repo_searcher.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:logic_blocks/logic_blocks.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:path/path.dart' as p;
import 'package:rxdart/subjects.dart';

/// The local model library: GGUFs bestie downloaded into its models folder,
/// found by scanning the user's folders, and the downloads on their way in.
///
/// Whenever the library changes, the model index is rewritten to list every
/// model in it that can run, which is all the inference server reads.
@repository
class LocalModelsRepository {
  LocalModelsRepository({
    required String modelsDir,
    required HubClient hub,
    required ModelDownloads downloads,
    required ModelIndexStore indexStore,
    List<String> folders = const [],
    Map<String, LocalModelPreferences> preferences = const {},
    FileSystem fileSystem = const LocalFileSystem(),
  }) : _modelsDir = fileSystem.path.normalize(modelsDir),
       _paths = fileSystem.path,
       _folders = _normalized(folders, fileSystem.path),
       _preferences = Map.unmodifiable(preferences),
       _publisher = IndexPublisher(indexStore),
       _downloads = downloads,
       _hub = hub,
       _resolver = RepoResolver(hub),
       _searcher = RepoSearcher(hub),
       _scan = ScanLogic(ModelScanner(fileSystem: fileSystem)) {
    _scan.start();
    _scanBinding = _scan.bind()
      ..onOutput<ScanPublished>(_onScanPublished)
      ..onOutput<ScanFailed>(_onScanFailed)
      ..onState<ScanState>((_) => _publish());
    _downloadChanges = _downloads.changes.listen(_onDownloadsChanged);
  }

  final String _modelsDir;
  final p.Context _paths;
  List<String> _folders;
  final IndexPublisher _publisher;
  final HubClient _hub;
  void setHubToken(String? token) {
    _hub.configureAccess(token);
  }

  final RepoResolver _resolver;
  final RepoSearcher _searcher;
  final ModelDownloads _downloads;
  final ScanLogic _scan;
  late final LogicBlockBinding<ScanState> _scanBinding;
  late final StreamSubscription<DownloadQueueChange> _downloadChanges;
  final _library = BehaviorSubject<ModelLibrary>.seeded(ModelLibrary.loading);

  /// Null until the first scan lands, so an empty index is never written
  /// over a full one at startup.
  List<LocalGguf>? _scanned;
  LibraryStatus _status = const LibraryLoading();
  Map<String, ModelReasoning> _overrides = const {};
  Map<String, LocalModelPreferences> _preferences;

  /// Replays the current revision once its write has settled.
  Stream<IndexPublicationResult> get publications => _publisher.results;

  Future<IndexPublicationResult> setPreferences(
    Map<String, LocalModelPreferences> preferences,
  ) {
    _preferences = Map.unmodifiable(preferences);
    _publish();
    return _publisher.current;
  }

  Future<IndexPublicationResult>? _preparing;
  Future<LedgerRestoreResult>? _starting;

  /// A headless launch only needs completed downloads and installed files.
  Future<IndexPublicationResult> prepareIndex() =>
      _preparing ??= _prepareIndex().whenComplete(() => _preparing = null);

  Future<IndexPublicationResult> _prepareIndex() async {
    await _downloads.loaded;
    await _rescan();
    return _publisher.current;
  }

  /// The library as it changes, opening with [current].
  Stream<ModelLibrary> get library => _library.stream;

  ModelLibrary get current => _library.value;

  /// Picks the download ledger up and scans every folder.
  Future<LedgerRestoreResult> start() =>
      _starting ??= _start().whenComplete(() => _starting = null);

  Future<LedgerRestoreResult> _start() async {
    final restored = await _downloads.loaded;
    await _rescan();
    return restored;
  }

  /// Waits for a fresh scan and the resulting index publication.
  Future<void> rescan() => _rescan();

  /// Replaces the user's folders and rescans.
  Future<void> setFolders(List<String> folders) {
    _folders = _normalized(folders, _paths);
    return rescan();
  }

  /// Reasoning the user chose per model id, in place of what was detected.
  void setReasoningOverrides(Map<String, ModelReasoning> overrides) {
    _overrides = Map.unmodifiable(overrides);
    _publish();
  }

  /// Hugging Face repos with GGUF files matching [query], most downloaded
  /// first; an empty [query] lists the most downloaded of all.
  Future<RepoSearchResult> searchRepos(
    String query, {
    int limit = 20,
    Duration timeout = const Duration(seconds: 10),
  }) => _searcher.search(query, limit: limit, timeout: timeout);

  Future<RepoResolution> resolveRepo(String repo) => _resolver.resolve(repo);

  Future<void> dispose() async {
    await _preparing;
    await _starting;
    await _downloadChanges.cancel();
    await _scan.task;
    _scanBinding.dispose();
    _scan.dispose();
    await _publisher.dispose();
    await _library.close();
  }

  List<String> get _roots => [_modelsDir, ..._folders];

  Future<void> _rescan() async {
    _scan.input(RescanRequested(_roots));
    await _scan.task;
    await _publisher.current;
  }

  /// A deleted model leaves the library at once, and any scan already under
  /// way, which may still have seen it, is dropped for a fresh one.
  void deleted(String localId) {
    _scanned = _scanned?.where((model) => model.id != localId).toList();
    _scan.input(RescanRequested(_roots));
    _publish();
  }

  void _onScanPublished(ScanPublished output) {
    _scanned = output.assets;
    _status = const LibraryReady();
    _downloads.listed(
      ModelsListed({for (final model in output.assets) model.path}),
    );
    _publish();
  }

  void _onScanFailed(ScanFailed output) {
    _status = LibraryScanFailed(output.error);
    _downloads.listed(ModelListingFailed(output.error));
    _publish();
  }

  void _onDownloadsChanged(DownloadQueueChange change) => switch (change) {
    DownloadsUpdated() => _publish(),
    DownloadFinished() => _scan.input(RescanRequested(_roots)),
  };

  void _publish() {
    final library = _compose();
    switch (library.status) {
      case LibraryReady():
        _publisher.publish(library);
      case LibraryScanFailed(:final error):
        _publisher.failed(error);
      case LibraryLoading():
        break;
    }
    _library.add(library);
  }

  ModelLibrary _compose() {
    final downloads = _downloads.current.downloads;
    final queued = _downloads.current.queuedPaths;
    final downloaded = _downloads.current.downloadedSources;
    final assets = _distinct([
      for (final asset in _scanned ?? const <LocalGguf>[])
        if (!queued.contains(asset.path))
          _attributed(asset, downloaded[asset.path]),
    ]);
    final models = _ordered([
      for (final model in assets.whereType<LocalModel>())
        if (model is ValidModel)
          model
              .selecting(_preferences[model.id]?.profile)
              .withReasoningOverride(_overrides[model.id])
        else
          model,
    ]);
    final projectors = assets.whereType<LocalProjector>().toList();
    return ModelLibrary(
      pairings: Map.unmodifiable({
        for (final model in models.whereType<ValidModel>())
          model.id: const ProjectorMatcher().resolve(
            model,
            _preferences[model.id]?.projector ?? const AutomaticProjector(),
            projectors,
          ),
      }),
      downloading: [
        for (final download in downloads)
          if (!download.status.needsAttention) download,
      ],
      needsAttention: [
        for (final download in downloads)
          if (download.status.needsAttention) download,
      ],
      models: models,
      projectors: projectors,
      scanning: _scan.value.scanning,
      status: _status,
      downloadsStatus: _downloads.current.status,
    );
  }

  /// Where the model came from: a download bestie remembers, a file bestie
  /// did not download in its own folder, or a folder of the user's.
  LocalGguf _attributed(LocalGguf model, DownloadedSource? downloaded) =>
      switch (model.source) {
        _ when downloaded != null => model.withSource(downloaded),
        final ScannedSource source when source.root == _modelsDir =>
          model.withSource(source.untracked),
        _ => model,
      };

  /// One model per id: copies of a file share an id, and the one bestie
  /// downloaded wins, then the one found first.
  static List<LocalGguf> _distinct(List<LocalGguf> models) {
    final byId = <String, LocalGguf>{};
    for (final model in models) {
      byId.update(
        model.id,
        (kept) => model.source is DownloadedSource ? model : kept,
        ifAbsent: () => model,
      );
    }
    return [...byId.values];
  }

  /// Runnable models first, then the rest, each by name.
  static List<LocalModel> _ordered(Iterable<LocalModel> models) =>
      models.toList()
        ..sort((first, second) => _sortKey(first).compareTo(_sortKey(second)));

  static String _sortKey(LocalModel model) =>
      '${model is ValidModel && model.profile != null ? 0 : 1}'
      '${model.displayName.toLowerCase()}';

  static List<String> _normalized(List<String> folders, p.Context paths) => [
    for (final folder in folders) paths.normalize(folder),
  ];
}

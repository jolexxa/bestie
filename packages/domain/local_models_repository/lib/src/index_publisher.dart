import 'package:intentions/intentions.dart';
import 'package:local_models_repository/src/local_models_repository.dart';
import 'package:local_models_repository/src/models/model_library.dart';
import 'package:local_server_protocol/local_server_protocol.dart';
import 'package:model_index_store/model_index_store.dart';
import 'package:rxdart/rxdart.dart';

/// Serializes writes. A reader joining mid-write waits for the latest
/// revision, while each writer gets the result of its own revision.
@PartOf(LocalModelsRepository)
final class IndexPublisher {
  IndexPublisher(this._store);

  final ModelIndexStore _store;
  final _results = BehaviorSubject<IndexPublicationResult?>.seeded(null);
  ModelIndex? _target;
  Future<IndexPublicationResult> _current = Future.value(
    const IndexPublicationFailed('The model scan has not completed.'),
  );
  int _revision = 0;

  Stream<IndexPublicationResult> get results => _results.stream.whereNotNull();
  Future<IndexPublicationResult> get current => _current;

  void publish(ModelLibrary library) {
    final index = ModelIndex(
      version: ModelIndex.currentVersion,
      models: List.unmodifiable(library.models.map(library.entryOf).nonNulls),
    );
    if (_target == index) return;
    _target = index;
    final revision = ++_revision;
    _results.add(null);
    _current = _current.then((_) async {
      if (revision != _revision) return _superseded;
      final write = await _store.write(index);
      if (revision != _revision) return _superseded;
      final result = switch (write) {
        StoreWritten() => IndexPublished(index),
        StoreWriteFailed(:final reason) => IndexPublicationFailed(reason),
      };
      if (result is IndexPublicationFailed) _target = null;
      _results.add(result);
      return result;
    });
  }

  void failed(String reason) {
    _target = null;
    final revision = ++_revision;
    _current = _current.then((_) {
      if (revision != _revision) return _superseded;
      final failure = IndexPublicationFailed(reason);
      _results.add(failure);
      return failure;
    });
  }

  static const _superseded = IndexPublicationFailed(
    'A newer model selection replaced this one.',
  );

  Future<void> dispose() async {
    await _current;
    await _results.close();
  }
}

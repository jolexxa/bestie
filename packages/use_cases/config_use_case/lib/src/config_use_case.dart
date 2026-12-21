import 'package:config_repository/config_repository.dart';
import 'package:config_use_case/src/config_session.dart';
import 'package:config_use_case/src/config_text_result.dart';
import 'package:intentions/intentions.dart';
import 'package:rxdart/rxdart.dart';

@useCase
class ConfigUseCase implements ConfigView {
  ConfigUseCase(this._repo);

  final ConfigRepository _repo;
  ConfigSession? _session;
  final _editing = BehaviorSubject<ConfigAddressBase?>.seeded(null);

  ConfigView get _activeView => _session ?? _repo;

  /// The address a front end is typing a value into, if any.
  ConfigAddressBase? get editingAddress => _editing.value;

  /// The address being typed into, now and as it changes.
  ValueStream<ConfigAddressBase?> get editingStream => _editing.stream;

  void beginSession() => _session ??= ConfigSession(_repo);

  ConfigCommitResult endSession() {
    final result = _session?.commit() ?? const ConfigCommitted();
    if (result is ConfigCommitted) {
      _session = null;
      _setEditing(null);
    }
    return result;
  }

  void cancelSession() {
    _session?.discardStaged();
    _session = null;
    _setEditing(null);
  }

  /// Marks [address] as being typed into; nothing happens outside a session.
  void beginEditing(ConfigAddressBase address) {
    if (_session == null) return;
    _setEditing(address);
  }

  void endEditing() => _setEditing(null);

  /// Parses and validates [text] for [address], then stages or commits it.
  ConfigTextResult applyText(ConfigAddressBase address, String text) {
    final field = address.key.field;
    final parsed = field.parseValue(text);
    if (parsed == null) return const ConfigTextRejected('Invalid value');
    if (field.validateValue(parsed) case Invalid(:final message)) {
      return ConfigTextRejected(message);
    }
    updateBase(
      address,
      field.secret && text.trim().isEmpty
          ? const ConfigEditBase.clear()
          : ConfigEditBase.set(parsed),
    );
    if (editingAddress == address) _setEditing(null);
    return const ConfigTextApplied();
  }

  void _setEditing(ConfigAddressBase? address) {
    if (_editing.value == address) return;
    _editing.add(address);
  }

  @override
  Object? resolveBase(ConfigAddressBase address) =>
      _activeView.resolveBase(address);

  @override
  T resolve<T>(ConfigAddress<T> address) => _activeView.resolve(address);

  @override
  ConfigMap readMap(ConfigMapCollection collection) =>
      _activeView.readMap(collection);

  /// Adds or replaces one collection entry using the normal edit pipeline.
  void setMapEntry(
    ConfigMapCollection collection,
    String id,
    ConfigMap value,
  ) => update(collection.entry(id), ConfigEdit.set(copyConfigMap(value)));

  /// Removes one collection entry using the normal edit pipeline.
  void removeMapEntry(ConfigMapCollection collection, String id) {
    if (!readMap(collection).containsKey(id)) return;
    update(collection.entry(id), const ConfigEdit<ConfigMap>.clear());
  }

  /// The collection now and after every distinct entry change.
  Stream<ConfigMap> watchMap(ConfigMapCollection collection) =>
      _repo.watchMap(collection);

  @override
  Resolved<Object?> inspectBase(ConfigAddressBase address) =>
      _activeView.inspectBase(address);

  @override
  Resolved<T> inspect<T>(ConfigAddress<T> address) =>
      _activeView.inspect(address);

  @override
  bool isExplicitBase(ConfigAddressBase address) =>
      _activeView.isExplicitBase(address);

  @override
  bool isExplicit<T>(ConfigAddress<T> address) =>
      _activeView.isExplicit(address);

  @override
  bool definesBase(ConfigAddressBase address) =>
      _activeView.definesBase(address);

  @override
  bool defines<T>(ConfigAddress<T> address) => _activeView.defines(address);

  void update<T>(ConfigAddress<T> address, ConfigEdit<T> edit) {
    updateBase(address, edit);
  }

  void updateBase(ConfigAddressBase address, ConfigEditBase edit) {
    final session = _session;
    if (session == null) {
      _repo.commit({address: edit});
      return;
    }
    session.updateBase(address, edit);
  }

  Stream<ConfigChange> get changes => _repo.changes;

  Stream<T> watch<T>(ConfigAddress<T> address) => _repo.watch(address);

  Future<void> dispose() async {
    await _editing.close();
    await _repo.dispose();
  }
}

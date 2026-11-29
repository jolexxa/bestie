import 'package:file/file.dart';
import 'package:file/memory.dart';
import 'package:test/test.dart';
import 'package:ui_state_store/ui_state_store.dart';

void main() {
  late FileSystem fs;
  late UiStateStore store;
  const path = '/home/.bestie/ui-state.json';

  setUp(() {
    fs = MemoryFileSystem.test();
    store = UiStateStore(file: path, fileSystem: fs);
  });

  const remembered = UiState(workspaceFraction: 0.6, workspaceOpen: false);

  test('missing file loads as nothing remembered', () {
    final loaded = store.load();
    expect(loaded.workspaceFraction, isNull);
    expect(loaded.workspaceOpen, isNull);
  });

  test('empty file loads as nothing remembered', () {
    fs.file(path)
      ..createSync(recursive: true)
      ..writeAsStringSync('   ');
    expect(store.load(), const UiState());
  });

  test('unparseable file loads as nothing remembered', () {
    fs.file(path)
      ..createSync(recursive: true)
      ..writeAsStringSync('{ not json');
    expect(store.load(), const UiState());
  });

  test('a document that is not the expected shape loads as nothing', () {
    fs.file(path)
      ..createSync(recursive: true)
      ..writeAsStringSync('{"workspaceFraction": "wide"}');
    expect(store.load(), const UiState());
  });

  test('saved state round-trips', () {
    store.save(remembered);
    expect(store.load(), remembered);
  });

  test('a field left out of the document is unset', () {
    fs.file(path)
      ..createSync(recursive: true)
      ..writeAsStringSync('{"workspaceOpen": true}');
    final loaded = store.load();
    expect(loaded.workspaceOpen, isTrue);
    expect(loaded.workspaceFraction, isNull);
  });

  test('the picker filter round-trips alongside the rest', () {
    store.save(const UiState(modelPickerFilter: 'openrouter'));
    final loaded = store.load();
    expect(loaded.modelPickerFilter, 'openrouter');
    expect(loaded.workspaceFraction, isNull);
  });

  test('a null picker filter round-trips as unset', () {
    store
      ..save(const UiState(modelPickerFilter: 'openrouter'))
      ..save(const UiState());
    expect(store.load(), const UiState());
  });

  test('save creates the parent directory', () {
    expect(fs.directory('/home/.bestie').existsSync(), isFalse);
    store.save(remembered);
    expect(fs.file(path).existsSync(), isTrue);
  });

  test('save leaves no temp file behind', () {
    store.save(remembered);
    expect(
      fs.directory('/home/.bestie').listSync().map((entry) => entry.path),
      [path],
    );
  });

  test('save overwrites a prior document', () {
    store
      ..save(remembered)
      ..save(const UiState(workspaceOpen: true));
    expect(store.load(), const UiState(workspaceOpen: true));
  });
}

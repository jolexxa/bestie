import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:ui_state_repository/ui_state_repository.dart';
import 'package:ui_state_store/ui_state_store.dart';

class _MockUiStateStore extends Mock implements UiStateStore {}

void main() {
  late _MockUiStateStore store;
  late UiStateRepository repository;

  /// The document as the store holds it, whoever wrote it last.
  late UiState document;

  setUpAll(() => registerFallbackValue(const UiState()));

  setUp(() {
    document = const UiState(workspaceOpen: false);
    store = _MockUiStateStore();
    when(() => store.load()).thenAnswer((_) => document);
    when(() => store.save(any())).thenAnswer((invocation) {
      document = invocation.positionalArguments.first as UiState;
    });
    repository = UiStateRepository(store: store);
  });

  test('reads the store on first use', () {
    verifyNever(() => store.load());
    expect(repository.current.workspaceOpen, isFalse);
    expect(repository.current.workspaceOpen, isFalse);
    verify(() => store.load()).called(1);
  });

  test('remembering the fraction keeps the rest and writes through', () {
    repository.rememberWorkspaceFraction(0.6);

    expect(
      repository.current,
      const UiState(workspaceFraction: 0.6, workspaceOpen: false),
    );
    verify(
      () => store.save(
        const UiState(workspaceFraction: 0.6, workspaceOpen: false),
      ),
    ).called(1);
  });

  test('remembering the open state keeps the rest and writes through', () {
    repository
      ..rememberWorkspaceFraction(0.6)
      ..rememberWorkspaceOpen(open: true);

    expect(
      repository.current,
      const UiState(workspaceFraction: 0.6, workspaceOpen: true),
    );
    verify(
      () => store.save(
        const UiState(workspaceFraction: 0.6, workspaceOpen: true),
      ),
    ).called(1);
  });

  test('a fact remembered by another instance survives a write', () {
    expect(repository.current, const UiState(workspaceOpen: false));
    document = const UiState(workspaceFraction: 0.3, workspaceOpen: true);

    repository.rememberWorkspaceOpen(open: false);

    const merged = UiState(workspaceFraction: 0.3, workspaceOpen: false);
    expect(repository.current, merged);
    verify(() => store.save(merged)).called(1);
  });

  test('remembering the picker filter keeps the rest and writes through', () {
    repository.rememberModelPickerFilter('fireworks');

    expect(
      repository.current,
      const UiState(modelPickerFilter: 'fireworks', workspaceOpen: false),
    );
    verify(
      () => store.save(
        const UiState(modelPickerFilter: 'fireworks', workspaceOpen: false),
      ),
    ).called(1);
  });

  test('remembering every provider clears the filter and writes through', () {
    document = const UiState(modelPickerFilter: 'openrouter');

    repository.rememberModelPickerFilter(null);

    expect(repository.current, const UiState());
    verify(() => store.save(const UiState())).called(1);
  });
}

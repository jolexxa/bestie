import 'package:mocktail/mocktail.dart';
import 'package:test/test.dart';
import 'package:ui_state_repository/ui_state_repository.dart';
import 'package:ui_state_store/ui_state_store.dart';

class _MockUiStateStore extends Mock implements UiStateStore {}

void main() {
  late _MockUiStateStore store;
  late UiStateRepository repository;

  setUpAll(() => registerFallbackValue(const UiState()));

  setUp(() {
    store = _MockUiStateStore();
    when(() => store.load()).thenReturn(const UiState(workspaceOpen: false));
    when(() => store.save(any())).thenReturn(null);
    repository = UiStateRepository(store: store);
  });

  test('reads the store once, on first use', () {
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
}

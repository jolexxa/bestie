import 'package:intentions/intentions.dart';
import 'package:ui_state_store/ui_state_store.dart';

/// What the app remembers about its own layout, read once and written
/// through as each fact is remembered.
@repository
class UiStateRepository {
  UiStateRepository({required UiStateStore store}) : _store = store;

  final UiStateStore _store;

  late UiState _current = _store.load();

  UiState get current => _current;

  void rememberWorkspaceFraction(double fraction) =>
      _remember(_current.copyWith(workspaceFraction: fraction));

  void rememberWorkspaceOpen({required bool open}) =>
      _remember(_current.copyWith(workspaceOpen: open));

  void _remember(UiState next) {
    _current = next;
    _store.save(next);
  }
}

import 'package:intentions/intentions.dart';
import 'package:ui_state_store/ui_state_store.dart';

/// What the app remembers about its own layout. Each fact is written over
/// what the document holds by then, so two instances of the app remembering
/// different facts keep each other's.
@repository
class UiStateRepository {
  UiStateRepository({required UiStateStore store}) : _store = store;

  final UiStateStore _store;

  late UiState _current = _store.load();

  UiState get current => _current;

  void rememberWorkspaceFraction(double fraction) =>
      _remember((state) => state.copyWith(workspaceFraction: fraction));

  void rememberWorkspaceOpen({required bool open}) =>
      _remember((state) => state.copyWith(workspaceOpen: open));

  /// Keeps the provider id the model picker is scoped to; null for all of
  /// them.
  void rememberModelPickerFilter(String? providerId) =>
      _remember((state) => state.copyWith(modelPickerFilter: providerId));

  void _remember(UiState Function(UiState state) change) {
    _current = change(_store.load());
    _store.save(_current);
  }
}

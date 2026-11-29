import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'ui_state.mapper.dart';

/// What the app remembers about its own layout: null for anything never
/// set, so the default applies.
@model
@MappableClass()
final class UiState with UiStateMappable {
  const UiState({
    this.workspaceFraction,
    this.workspaceOpen,
    this.modelPickerFilter,
  });

  /// The chat's share of a split screen once the handle has been dragged.
  final double? workspaceFraction;

  /// Whether the workspace was beside the chat the last time the screen was
  /// wide enough for it.
  final bool? workspaceOpen;

  /// The provider id the model picker is scoped to; null for every provider.
  final String? modelPickerFilter;
}

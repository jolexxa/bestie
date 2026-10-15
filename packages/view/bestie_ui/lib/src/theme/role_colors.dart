import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';
import 'package:nocterm/nocterm.dart';

/// One semantic role's five facets. A role means exactly one thing (accent,
/// info, success, warning, danger, special); these are the ways it shows.
@model
@immutable
class RoleColors {
  const RoleColors({
    required this.text,
    required this.subtle,
    required this.border,
    required this.solid,
    required this.onSolid,
  });

  /// The role as ink on a surface.
  final Color text;

  /// A faint fill tinted by the role.
  final Color subtle;

  /// An edge or bar in the role.
  final Color border;

  /// A full-strength fill.
  final Color solid;

  /// Ink on top of [solid].
  final Color onSolid;

  @override
  bool operator ==(Object other) =>
      other is RoleColors &&
      other.text == text &&
      other.subtle == subtle &&
      other.border == border &&
      other.solid == solid &&
      other.onSolid == onSolid;

  @override
  int get hashCode => Object.hash(text, subtle, border, solid, onSolid);
}

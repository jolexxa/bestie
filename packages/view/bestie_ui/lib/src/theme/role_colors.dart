import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

part 'role_colors.mapper.dart';

/// One semantic role's five facets.
@model
@MappableClass()
class RoleColors with RoleColorsMappable {
  const RoleColors({
    required this.text,
    required this.subtle,
    required this.subtleStrong,
    required this.border,
    required this.solid,
    required this.onSolid,
  });

  /// The role as ink on a surface.
  final Color text;

  /// A faint fill tinted by the role.
  final Color subtle;

  /// The faint fill, firmer: the focused one among [subtle] fills.
  final Color subtleStrong;

  /// An edge or bar in the role.
  final Color border;

  /// A full-strength fill.
  final Color solid;

  /// Ink on top of [solid].
  final Color onSolid;
}

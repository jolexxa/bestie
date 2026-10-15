import 'package:bestie_ui/src/theme/role_colors.dart';
import 'package:intentions/intentions.dart';
import 'package:nocterm/nocterm.dart';

/// Visual style for a banner notification.
///
/// Each style resolves to a body color, a gutter color beside it, and the
/// text color on the body, from the active app theme.
enum BannerStyle {
  /// Accent banner. The default.
  normal,

  /// Informational banner (info palette).
  info,

  /// Success banner (success palette).
  success,

  /// Error banner (danger palette).
  error,

  /// Neutral banner on the overlay surface.
  muted,
}

/// Resolved colors for rendering a banner of a particular [BannerStyle]
/// against the active app theme.
@model
class BannerPalette {
  /// Creates a [BannerPalette].
  const BannerPalette({
    required this.body,
    required this.gutter,
    required this.onBody,
  });

  /// The solid of [role] as the body, its border as the gutter.
  BannerPalette.role(RoleColors role)
    : body = role.solid,
      gutter = role.border,
      onBody = role.onSolid;

  /// Background color for the message area.
  final Color body;

  /// Background color for the leading icon gutter.
  final Color gutter;

  /// Foreground color for text and icon glyphs.
  final Color onBody;
}

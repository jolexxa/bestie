import 'package:meta/meta.dart';

/// One scope a choice picker offers above its options; a null [value] is
/// every scope at once.
@immutable
final class OptionChip<T> {
  const OptionChip({required this.label, this.value});

  final String label;

  /// Identifies the scope; the picker lists every option when null.
  final T? value;
}

import 'dart:math' as math;

import 'package:intentions/intentions.dart';
import 'package:meta/meta.dart';

/// Part of the UI which can be dropped when space does not allow.
@model
@immutable
class DropPart<T> {
  const DropPart(this.key, {required this.ideal, this.min});

  final T key;

  /// Cells or rows the part takes when there is room.
  final int ideal;

  final int? min;

  bool get flexible => min != null;
}

/// One step of a drop order: what gives way next.
@immutable
sealed class DropStep<T> {
  const DropStep(this.part);

  /// Shrinks [part] to [to] cells or rows.
  const factory DropStep.shrink(T part, {required int to}) = ShrinkStep<T>;

  /// Removes [part].
  const factory DropStep.remove(T part) = RemoveStep<T>;

  final T part;
}

@model
final class ShrinkStep<T> extends DropStep<T> {
  const ShrinkStep(super.part, {required this.to});

  final int to;
}

@model
final class RemoveStep<T> extends DropStep<T> {
  const RemoveStep(super.part);
}

/// What a stack shows at some room, and how many steps it took.
@model
@immutable
class DropLayout<T> {
  const DropLayout._(this._extents, this.stepsApplied);

  final Map<T, int> _extents;

  /// How far down the order the stack had to go.
  final int stepsApplied;

  /// The part's extent, or null when it was dropped.
  int? extentOf(T part) => _extents[part];

  bool shows(T part) => _extents.containsKey(part);

  /// Cells or rows the shown parts take together.
  int get used => _extents.values.fold(0, (sum, extent) => sum + extent);
}

/// What is dropped from the interface, in order, when a UI stack
/// runs out of room.
@model
@immutable
class DropOrder<T> {
  const DropOrder({required this.parts, required this.steps});

  /// The stack, in layout order.
  final List<DropPart<T>> parts;

  /// First to go first.
  final List<DropStep<T>> steps;

  /// Starts from every part's ideal, lets the flexible parts absorb down to
  /// their minimums, then applies [steps] until the stack fits [room]. Room
  /// left over restores the flexible parts still shown toward their ideals,
  /// in order, and what remains goes to the first of them. When the steps
  /// run out the stack is returned as it stands.
  DropLayout<T> fit(int room) {
    final extents = {for (final part in parts) part.key: part.ideal};
    int overflow() => extents.values.fold(-room, (sum, extent) => sum + extent);

    for (final part in parts.where((part) => part.flexible)) {
      if (overflow() <= 0) break;
      final give = math.min(extents[part.key]! - part.min!, overflow());
      extents[part.key] = extents[part.key]! - math.max(give, 0);
    }

    var applied = 0;
    for (final step in steps) {
      if (overflow() <= 0) break;
      applied++;
      final current = extents[step.part];
      if (current == null) continue;
      switch (step) {
        case ShrinkStep<T>(:final to):
          extents[step.part] = math.min(current, to);
        case RemoveStep<T>():
          extents.remove(step.part);
      }
    }

    final flexibleShown = parts
        .where((part) => part.flexible && extents.containsKey(part.key))
        .toList();
    for (final part in flexibleShown) {
      final spare = -overflow();
      if (spare <= 0) break;
      final restore = math.min(part.ideal - extents[part.key]!, spare);
      extents[part.key] = extents[part.key]! + math.max(restore, 0);
    }
    final spare = -overflow();
    if (spare > 0 && flexibleShown.isNotEmpty) {
      final first = flexibleShown.first.key;
      extents[first] = extents[first]! + spare;
    }
    return DropLayout._(extents, applied);
  }
}

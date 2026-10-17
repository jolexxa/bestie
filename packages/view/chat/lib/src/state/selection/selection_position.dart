import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'selection_position.mapper.dart';

/// Concrete position addressed by the selection cursor.
///
/// [itemIndex] points into the timeline-items list. [subIndex] is the
/// sub-slot within that item: `0` is the row itself; `1..N` address
/// selectable children (e.g. attachments under a message).
@model
@MappableClass()
class SelectionPosition with SelectionPositionMappable {
  const SelectionPosition({required this.itemIndex, required this.subIndex});

  final int itemIndex;
  final int subIndex;
}

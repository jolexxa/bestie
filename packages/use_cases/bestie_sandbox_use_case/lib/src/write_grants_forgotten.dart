import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'write_grants_forgotten.mapper.dart';

/// The user took back every directory they had granted the agent's programs
/// write access to.
@model
@MappableClass()
final class WriteGrantsForgotten with WriteGrantsForgottenMappable {
  const WriteGrantsForgotten({required this.directories});

  /// The directories taken back, possibly none.
  final List<String> directories;
}

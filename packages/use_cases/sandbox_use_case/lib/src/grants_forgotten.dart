import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';
import 'package:sandbox_repository/sandbox_repository.dart';

part 'grants_forgotten.mapper.dart';

/// Access removed after the new policy is active.
@model
@MappableClass()
final class GrantsForgotten with GrantsForgottenMappable {
  const GrantsForgotten({required this.paths, this.mode = AccessMode.write});

  final List<String> paths;
  final AccessMode mode;
}

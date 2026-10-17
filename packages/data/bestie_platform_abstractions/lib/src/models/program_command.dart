import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'program_command.mapper.dart';

/// How to start a program bestie ships: the executable, plus the arguments
/// that come before the program's own.
@model
@MappableClass()
final class ProgramCommand with ProgramCommandMappable {
  const ProgramCommand({required this.executable, this.arguments = const []});

  final String executable;

  final List<String> arguments;

  @override
  String toString() => [executable, ...arguments].join(' ');
}

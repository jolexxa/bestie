import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'model_load_options.mapper.dart';

/// How the built-in server is asked to load every model, as configured.
@model
@MappableClass()
final class ModelLoadOptions with ModelLoadOptionsMappable {
  const ModelLoadOptions({this.contextCap});

  /// Nothing has been configured: the server decides everything itself.
  static const defaults = ModelLoadOptions();

  /// The most context to run a model with; null for as much as fits.
  final int? contextCap;

  @override
  String toString() => 'ModelLoadOptions(contextCap: $contextCap)';
}

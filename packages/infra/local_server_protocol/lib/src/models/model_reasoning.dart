import 'package:dart_mappable/dart_mappable.dart';

part 'model_reasoning.mapper.dart';

final class _ModelReasoningEffortsHook extends MappingHook {
  const _ModelReasoningEffortsHook();

  @override
  Object? beforeEncode(Object? value) => switch (value) {
    ModelReasoningEfforts(:final canDisable, :final defaultEffort) => {
      'kind': 'efforts',
      'efforts': value.efforts,
      if (canDisable) 'can_disable': true,
      'default_effort': ?defaultEffort,
    },
    _ => value,
  };
}

/// Whether a model thinks and how a request can steer it.
@MappableClass(caseStyle: CaseStyle.snakeCase, discriminatorKey: 'kind')
sealed class ModelReasoning with ModelReasoningMappable {
  const ModelReasoning();
}

/// The model never thinks.
@MappableClass(discriminatorValue: 'none')
final class ModelReasoningNone extends ModelReasoning
    with ModelReasoningNoneMappable {
  const ModelReasoningNone();
}

/// Thinking can be switched on or off.
@MappableClass(discriminatorValue: 'toggle')
final class ModelReasoningToggle extends ModelReasoning
    with ModelReasoningToggleMappable {
  const ModelReasoningToggle();
}

/// Thinking is chosen from named effort levels.
@MappableClass(
  discriminatorValue: 'efforts',
  hook: _ModelReasoningEffortsHook(),
)
final class ModelReasoningEfforts extends ModelReasoning
    with ModelReasoningEffortsMappable {
  const ModelReasoningEfforts({
    required this.efforts,
    this.canDisable = false,
    this.defaultEffort,
  });

  /// Accepted effort names, cheapest first.
  final List<String> efforts;

  /// Whether the model can skip reasoning altogether.
  final bool canDisable;

  /// The effort used when a request does not choose one.
  final String? defaultEffort;

  /// Older servers omit the default and prefer medium when available.
  String get effectiveDefault =>
      defaultEffort ?? (efforts.contains('medium') ? 'medium' : efforts.first);
}

/// The model always thinks.
@MappableClass(discriminatorValue: 'always')
final class ModelReasoningAlways extends ModelReasoning
    with ModelReasoningAlwaysMappable {
  const ModelReasoningAlways();
}

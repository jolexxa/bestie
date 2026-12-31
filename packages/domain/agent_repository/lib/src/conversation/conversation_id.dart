import 'package:intentions/intentions.dart';
import 'package:uuid/uuid.dart';

/// A conversation is also a directory and a boundary for late job reports.
/// Older journals used the creation time in milliseconds as their name.
@model
abstract final class ConversationId {
  static final _legacy = RegExp(r'^[0-9]{1,20}$');
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  );

  static String create() => const Uuid().v7();

  static bool isValid(String value) =>
      _legacy.hasMatch(value) || _uuid.hasMatch(value);
}

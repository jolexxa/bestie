import 'package:dart_mappable/dart_mappable.dart';
import 'package:intentions/intentions.dart';

part 'write_access_request.mapper.dart';

/// An agent's ask, awaiting the user: may its programs write under [path]?
@model
@MappableClass()
final class AccessRequest with AccessRequestMappable {
  const AccessRequest({
    required this.id,
    required this.path,
    required this.shownPath,
    required this.reason,
    required this.agentId,
    this.callId,
    this.create = false,
  });

  final bool create;

  /// Names this ask for the answer to find it.
  final String id;

  /// The originating tool call when available.
  final String? callId;

  /// The directory asked for, normalized and absolute.
  final String path;

  /// [path] as the user knows it: their home directory shortened to `~`.
  final String shownPath;

  /// The agent's one sentence on why.
  final String reason;

  /// The agent asking.
  final String agentId;
}

typedef WriteAccessRequest = AccessRequest;

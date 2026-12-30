import 'package:intentions/intentions.dart';

/// Which answer to an permission request keyboard focus rests on.
@model
enum ApprovalChoice {
  /// Say yes.
  allow,

  /// Say no: where focus opens, so a stray Enter grants nothing.
  deny;

  /// The other answer.
  ApprovalChoice get other => switch (this) {
    allow => deny,
    deny => allow,
  };

  /// Whether this answer says yes.
  bool get allows => this == allow;
}

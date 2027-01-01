/// Single-use authority for one serialized request. Consume immediately before
/// transport handoff so a withdrawal during preparation still prevents send.
final class LaunchPermit {
  LaunchPermit(bool Function() authorize) : _authorize = authorize;

  bool Function()? _authorize;
  bool? _result;
  bool get refused => _result == false;

  bool consume() {
    final authorize = _authorize;
    _authorize = null;
    if (authorize == null) return false;
    return _result = authorize();
  }
}

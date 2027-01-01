/// The owner checks the frozen inputs at transport handoff.
abstract interface class LaunchAuthority {
  bool get current;
}

/// One serialized request. Consumption and cancellation both drop the owner.
final class LaunchPermit {
  LaunchPermit(LaunchAuthority authority) : _authority = authority;

  /// Requests outside a managed session still cannot be replayed.
  LaunchPermit.unrestricted() : this(const _Unrestricted());

  LaunchAuthority? _authority;
  bool _refused = false;
  bool get refused => _refused;

  void expire() => _authority = null;

  bool consume() {
    final authority = _authority;
    if (authority == null) return false;
    expire();
    _refused = !authority.current;
    return !_refused;
  }
}

final class _Unrestricted implements LaunchAuthority {
  const _Unrestricted();
  @override
  bool get current => true;
}

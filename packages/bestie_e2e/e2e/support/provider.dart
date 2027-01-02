abstract interface class TestProvider {
  String get tag;
  String get displayName;
  Future<Map<String, Object>> start();
}
